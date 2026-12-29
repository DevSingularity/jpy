import Foundation
import Observation

/// Knows whether a newer jpy exists. It only looks when asked, or once a week if the person turned that on.
@MainActor @Observable
final class UpdateModel {
    private struct Saved: Codable { var checked: Date; var release: Release }

    let current: AppVersion?
    var isChecking: Bool { running != nil }
    private var running: Task<Void, Never>?
    private(set) var newest: Release?
    private(set) var failure: UpdateFailure?

    @ObservationIgnored private let feed: ReleaseFeed
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var choice: ChoiceWatch<Bool>?
    @ObservationIgnored private var weekly: Task<Void, Never>?
    private static let key = "updates"
    static let week: TimeInterval = 7 * 24 * 3600
    /// After a check that failed.
    static let day: TimeInterval = 24 * 3600

    init(feed: ReleaseFeed = .live, current: AppVersion? = .current, defaults: UserDefaults?, now: @escaping () -> Date = Date.init) {
        (self.feed, self.current, self.defaults, self.now) = (feed, current, defaults, now)
        newest = saved?.release
    }

    /// A newer version than this one, if one was found.
    var available: Release? {
        guard let newest, let current, newest.version > current else { return nil }
        return newest
    }

    /// Joins a check that is already under way.
    func check() async {
        let task = running ?? Task { await ask() }
        running = task
        await task.value
    }

    private func ask() async {
        defer { running = nil }
        do throws(UpdateFailure) {
            let release = try await feed.newest()
            (newest, failure) = (release, nil)
            defaults?.set(try? JSONEncoder().encode(Saved(checked: now(), release: release)), forKey: Self.key)
        } catch {
            failure = error
        }
    }

    // MARK: Once a week

    func followChoice(in preferences: Preferences) {
        choice = ChoiceWatch { preferences.values.checksForUpdates } onChange: { [weak self] in self?.setWeekly($0) }
    }

    private func setWeekly(_ isOn: Bool) {
        weekly?.cancel()
        weekly = !isOn ? nil : Task { [weak self] in
            while let wait = self?.nextWait {
                // The continuous clock counts time asleep. An hour of slack lets macOS pick a cheap moment.
                try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(3600), clock: .continuous)
                guard !Task.isCancelled else { return }
                await self?.check()
            }
        }
    }

    var nextWait: TimeInterval {
        if failure != nil { return Self.day }
        guard let checked = saved?.checked else { return 0 }
        // A clock that was set back must not put the next check years away.
        return min(max(checked.addingTimeInterval(Self.week).timeIntervalSince(now()), 0), Self.week)
    }

    private var saved: Saved? {
        defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    }
}
