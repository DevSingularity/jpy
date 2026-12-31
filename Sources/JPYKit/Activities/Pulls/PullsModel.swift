import Foundation
import Observation
import SwiftUI

@MainActor @Observable
final class PullsModel: ActivityModel {
    enum Status: Equatable {
        case noToken, loading, ready, invalidScope, failed(PullFailure)
    }

    private struct Plan: Equatable {
        let scope: PullScope
        let revision: Int
        let closed: PullsOptions.Closed?
        let says: Bool
    }

    private let connections: Connections
    private let preferences: Preferences
    private let client: GitHubPulls
    private(set) var status = Status.noToken
    private var full = PullLists()
    private(set) var fullLoaded = false
    private var current = PullLists()
    private var isDemo = false
    @ObservationIgnored var openConnections: () -> Void = {}
    @ObservationIgnored var warn: (HUDEvent) -> Void = { _ in }
    @ObservationIgnored private var notices = CheckNotices()
    @ObservationIgnored private var active = false
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var observer = UUID()
    @ObservationIgnored private var plan: Plan?
    @ObservationIgnored private var lastIdentity: Plan?
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var lastFullAttempt: Date?
    @ObservationIgnored private var retryAt: Date?
    @ObservationIgnored private var failureCount = 0
    @ObservationIgnored private var work: Task<Void, Never>?

    convenience init(connections: Connections, preferences: Preferences) {
        self.init(connections: connections, preferences: preferences, transport: WebTransport())
    }

    init(connections: Connections, preferences: Preferences, transport: any TaskTransport) {
        self.connections = connections
        self.preferences = preferences
        client = GitHubPulls(transport: transport)
    }

    var scopeText: String {
        preferences.values.pullsOptions.scope ?? preferences.values.pullsRepositories.joined(separator: ", ")
    }

    private var options: PullsOptions { preferences.values.pullsOptions }
    private var scope: PullScope { PullScope(scopeText) }

    var lists: PullLists { full.filtered(options, scope: scope) }

    var compact: CompactItem? {
        guard isDemo || preferences.values.showsWhileClosed(.pulls), status == .ready else { return nil }
        let reviews = options.closed == .reviews
        let scope = scope
        guard scope.isValid else { return nil }
        let options = options
        let items = reviews ? current.reviews : current.mine
        let count = items.lazy.filter { options.includes($0, in: scope) && (reviews || $0.checks == .failing) }.count
        let more = reviews ? current.moreReviews : current.moreMine
        guard count > 0 || more else { return nil }
        let amount = "\(count)\(more ? " or more" : "")"
        return CompactItem(activity: .pulls, symbol: reviews ? ActivityID.pulls.symbol : "xmark.circle",
                           tint: reviews ? ActivityID.pulls.tint : Theme.red, text: "\(count)\(more ? "+" : "")",
                           leading: reviews ? "Reviews" : "Checks", needsAttention: !reviews,
                           spoken: reviews ? "\(amount) \(count == 1 && !more ? "review" : "reviews") waiting" : "\(amount) with failing checks")
    }

    func start() {
        guard !isDemo, !active else { return }
        active = true
        observe(observer)
        reconcile()
    }

    func stop() {
        active = false
        visible = false
        observer = UUID()
        cancel()
    }

    func setVisible(_ visible: Bool) {
        if visible, !active { start() }
        self.visible = visible
        reconcile()
    }

    func loadDemo() {
        stop()
        isDemo = true
        status = .ready
        full = .demo
        fullLoaded = true
        current = .demo
    }

    /// For pictures.
    func showDemo(_ failure: PullFailure) { status = .failed(failure) }

    private func observe(_ id: UUID) {
        withObservationTracking {
            _ = (preferences.values, preferences.isNotchSeen)
            _ = connections.revision
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.observer == id else { return }
                self.observe(id)
                self.reconcile()
            }
        }
    }

    private func cancel() {
        work?.cancel()
        work = nil
        plan = nil
    }

    private func reconcile() {
        guard !isDemo, active, visible || preferences.followsWhileClosed(.pulls) else {
            cancel()
            return
        }
        let next = Plan(scope: scope, revision: connections.revision, closed: visible ? nil : options.closed, says: options.saysWhenChecksFinish)
        guard plan != next else { return }
        cancel()
        plan = next
        let tokenChanged = lastIdentity?.revision != next.revision
        let scopeChanged = lastIdentity.map { $0.scope != next.scope } ?? false
        if tokenChanged {
            retryAt = nil
            failureCount = 0
        }
        if lastIdentity?.scope != next.scope || tokenChanged {
            full = PullLists()
            notices = CheckNotices()
            fullLoaded = false
            current = PullLists()
            lastFullAttempt = nil
            status = .loading
        }
        lastIdentity = next
        guard next.scope.isValid else { status = .invalidScope; return }
        guard usesCLI || Self.trimmed(connections.token(for: .github)) != nil else { status = .noToken; return }
        run(next, earliest: scopeChanged ? Date().addingTimeInterval(0.45) : .distantPast)
    }

    private static func trimmed(_ token: String?) -> String? {
        let token = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        return token?.isEmpty == false ? token : nil
    }

    /// The login is the one of GitHub's command line tool.
    var usesCLI: Bool { connections.usesGitHubCLI }

    /// After a failure that stays until somebody does something about it.
    func retry() {
        cancel()
        (lastAttempt, lastFullAttempt) = (nil, nil)
        status = .loading
        reconcile()
    }

    private func fetch(_ plan: Plan) async throws -> (PullLists, Date?) {
        guard let token = Self.trimmed(try await connections.githubToken()) else { throw PullFailure.badToken }
        do { return try await client.fetch(token: token, scope: plan.scope, closed: plan.closed, checks: plan.says) } catch PullFailure.badToken where usesCLI {
            // Some logins last only hours, and the tool renews its own whenever somebody uses it.
            guard let newer = try await connections.githubToken(insteadOf: token), newer != token else { throw PullFailure.badToken }
            return try await client.fetch(token: newer, scope: plan.scope, closed: plan.closed, checks: plan.says)
        }
    }

    private func run(_ plan: Plan, earliest: Date) {
        work = Task { [weak self] in
            while !Task.isCancelled, let self {
                guard self.isCurrent(plan) else { return }
                let cadence: TimeInterval = plan.closed == nil ? (self.fullLoaded ? 60 : 5) : plan.says && self.notices.isWaiting ? 60 : self.preferences.savesPower ? 900 : 300
                let last = plan.closed == nil ? self.lastFullAttempt : self.lastAttempt
                let due = last?.addingTimeInterval(cadence) ?? .distantPast
                let delay = max(earliest, due, self.retryAt ?? .distantPast).timeIntervalSinceNow
                if delay > 0 {
                    do { try await Task.sleep(for: .seconds(delay), tolerance: .seconds(plan.closed == nil ? 0 : delay / 10)) } catch { return }
                    continue
                }
                self.lastAttempt = Date()
                if plan.closed == nil { self.lastFullAttempt = self.lastAttempt }
                if self.status == .noToken { self.status = .loading }
                do {
                    let (lists, reset) = try await self.fetch(plan)
                    guard !Task.isCancelled, self.isCurrent(plan) else { return }
                    switch plan.closed {
                    case nil:
                        self.full = lists
                        self.fullLoaded = true
                        self.current = lists
                    case .reviews:
                        self.current.reviews = lists.reviews
                        self.current.moreReviews = lists.moreReviews
                    case .failures:
                        self.current.mine = lists.mine
                        self.current.moreMine = lists.moreMine
                    }
                    self.retryAt = reset
                    self.failureCount = 0
                    self.status = .ready
                    if plan.says { self.sayWhenDone(lists.mine) }
                } catch {
                    guard !Task.isCancelled, self.isCurrent(plan) else { return }
                    let failure = (error as? GitHubCLI.Failure).map(PullFailure.cli) ?? error as? PullFailure ?? .unavailable
                    self.failureCount = min(self.failureCount + 1, 7)
                    let backoff = Date().addingTimeInterval(Self.pause(after: failure, count: self.failureCount))
                    switch failure {
                    case .badToken, .missingRights, .cli:
                        self.status = .failed(failure)
                        self.work = nil
                        return
                    case .rateLimited(let until):
                        let retry = max(until, backoff)
                        self.retryAt = retry
                        self.status = .failed(.rateLimited(retry))
                    case .offline, .unavailable:
                        self.retryAt = backoff
                        self.status = .failed(failure)
                    }
                }
            }
        }
    }

    /// Nothing reaches GitHub while offline, so there is nobody to spare.
    nonisolated static func pause(after failure: PullFailure, count: Int) -> TimeInterval { failure == .offline ? 60 : 60 * pow(2, Double(count - 1)) }

    private func sayWhenDone(_ mine: [PullRequest]) {
        let scope = scope, options = options
        if let event = notices.next(mine.filter { options.includes($0, in: scope) }) { warn(event) }
    }

    private func isCurrent(_ plan: Plan) -> Bool {
        self.plan == plan && active && plan.revision == connections.revision && plan.scope == scope
            && (plan.closed == nil ? visible : !visible && preferences.followsWhileClosed(.pulls) && options.closed == plan.closed)
    }
}
