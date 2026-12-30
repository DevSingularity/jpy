import Foundation
import Observation

@MainActor @Observable
final class AgentsModel: ActivityModel {
    enum Sampling: Equatable {
        case visible([AgentTool])
        case closed([AgentTool], includesLimits: Bool, includesRuns: Bool)
    }

    let preferences: Preferences
    private(set) var snapshots: [AgentTool: AgentSnapshot] = [:]
    private(set) var samplingMode: Sampling?
    private var compactData = AgentCompactData()
    private var now = Date.distantPast

    @ObservationIgnored private var reader: AgentsReader?
    @ObservationIgnored private var sampling: Task<Void, Never>?
    @ObservationIgnored private var compactExpiry: Task<Void, Never>?
    @ObservationIgnored private var watchingPreferences = false
    @ObservationIgnored private var running = false
    @ObservationIgnored private var visible = false
    @ObservationIgnored private(set) var demo = false
    @ObservationIgnored private var alerts = LimitAlerts()
    @ObservationIgnored private var doneNotices = AgentDoneNotices()
    @ObservationIgnored var openSettings: (() -> Void)?
    @ObservationIgnored var warn: (AgentAlert) -> Void = { _ in }

    let live: AgentLive

    convenience init(preferences: Preferences? = nil) {
        self.init(preferences: preferences ?? Preferences(defaults: nil), reader: nil)
    }

    init(preferences: Preferences, reader: AgentsReader?, live: AgentLive? = nil) {
        self.preferences = preferences
        self.reader = reader
        self.live = live ?? AgentLive()
        self.live.options = { preferences.values.agentsOptions }
    }

    var options: AgentsOptions {
        get { preferences.values.agentsOptions }
        set { preferences.values.agentsOptions = newValue }
    }

    var compact: CompactItem? {
        guard demo || samplingMode != nil, preferences.values.showsWhileClosed(.agents) else { return nil }
        return live.compact ?? compactData.item(options: options, now: now)
    }

    var limitRunouts: [AgentTool: [AgentLimitWindow: Date]] {
        guard demo || samplingMode != nil else { return [:] }
        return options.orderedTools.reduce(into: [:]) { result, tool in
            let limits = compactData.limits[tool]
            let dates = AgentLimitWindow.allCases.reduce(into: [AgentLimitWindow: Date]()) { dates, window in
                dates[window] = limits?[window]?.projectedRunout(at: now, in: window)
            }
            if !dates.isEmpty { result[tool] = dates }
        }
    }

    var weeklyResetsWithUnusedLimit: [AgentTool: Date] {
        guard demo || samplingMode != nil else { return [:] }
        return options.orderedTools.reduce(into: [:]) { result, tool in
            guard let week = compactData.limits[tool]?.weekly, week.resetsSoonWithMostUnused(at: now) else { return }
            result[tool] = week.resetsAt
        }
    }

    func start() {
        guard !running, !demo else { return }
        running = true
        observePreferences()
        syncSampling()
    }

    func stop() {
        running = false
        visible = false
        syncSampling()
    }

    func setVisible(_ visible: Bool) {
        guard !demo, self.visible != visible else { return }
        self.visible = visible
        if visible { observePreferences() }
        syncSampling()
    }

    func loadDemo() {
        demo = true
        syncSampling()
        snapshots = AgentDemo.snapshots()
        now = snapshots[.codex]?.now ?? .distantPast
        compactData = AgentCompactData(writes: snapshots.compactMapValues { $0.session?.modified },
                                       limits: snapshots.mapValues(\.limits), runs: snapshots.values.flatMap(\.runs))
    }

    private func observePreferences() {
        guard !watchingPreferences, !demo, running || visible else { return }
        watchingPreferences = true
        withObservationTracking {
            _ = preferences.values
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.watchingPreferences = false
                self.observePreferences()
                self.syncSampling()
                self.scheduleCompactExpiry()
            }
        }
    }

    private func syncLive() {
        let isWanted = !demo && options.followsSessions && (visible || running && preferences.values.showsWhileClosed(.agents))
        isWanted ? live.start() : live.stop()
    }

    private func syncSampling() {
        syncLive()
        let tools = options.orderedTools
        let mode: Sampling? = if demo || tools.isEmpty { nil }
        else if visible { .visible(tools) }
        else if running, preferences.values.showsWhileClosed(.agents) {
            .closed(tools, includesLimits: options.compact.needsLimits, includesRuns: options.compact == .sessions || options.saysWhenDone)
        } else { nil }

        guard mode != samplingMode else { return }
        sampling?.cancel()
        compactExpiry?.cancel()
        samplingMode = mode
        guard let mode else {
            if !demo {
                compactData.writes = [:]
                compactData.runs = []
                doneNotices = AgentDoneNotices()
            }
            return
        }

        if reader == nil {
            let paths = AgentPaths.local(home: FileManager.default.homeDirectoryForCurrentUser,
                                         environment: ProcessInfo.processInfo.environment)
            reader = AgentsReader(paths: paths)
        }
        guard let reader else { return }

        sampling = Task(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                let measuredAt = Date()
                switch mode {
                case .visible(let tools):
                    let snapshots = await reader.refresh(now: measuredAt, calendar: .autoupdatingCurrent, tools: tools) { @MainActor [weak self] known in
                        guard !Task.isCancelled else { return }
                        self?.snapshots.merge(known) { _, current in current }
                    }
                    guard !Task.isCancelled, let self else { return }
                    self.snapshots.merge(snapshots) { _, current in current }
                    self.receive(AgentCompactData(writes: snapshots.compactMapValues { $0.session?.modified },
                                                  limits: snapshots.mapValues(\.limits), runs: snapshots.values.flatMap(\.runs)))
                case .closed(let tools, let includesLimits, let includesRuns):
                    let data = await reader.compactData(now: measuredAt, tools: tools, includesLimits: includesLimits, includesRuns: includesRuns)
                    guard !Task.isCancelled, let self else { return }
                    self.receive(data)
                }
                try? await Task.sleep(for: .seconds(mode.interval))
            }
        }
    }

    private func receive(_ data: AgentCompactData) {
        compactData.writes = data.writes
        compactData.runs = data.runs
        compactData.limits.merge(data.limits) { _, current in current }
        now = Date()
        if options.warnsAboutLimits, let alert = alerts.next(limits: compactData.limits, tools: options.orderedTools, now: now) {
            warn(.limit(alert))
        } else {
            sayWhenDone()
        }
        scheduleCompactExpiry()
    }

    private func sayWhenDone() {
        guard options.saysWhenDone else { return doneNotices = AgentDoneNotices() }
        guard let run = doneNotices.next(compactData.runs, now: now) else { return }
        warn(.done(run.tool, project: options.showsProject ? run.project : nil))
    }

    private func scheduleCompactExpiry() {
        compactExpiry?.cancel()
        guard !demo, samplingMode != nil, preferences.values.showsWhileClosed(.agents) else { return }
        now = Date()
        guard let expiry = compactData.nextExpiry(options: options, now: now) else { return }
        let interval = expiry.timeIntervalSince(now)
        compactExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(interval))
            guard !Task.isCancelled else { return }
            self?.scheduleCompactExpiry()
        }
    }
}

private extension AgentsModel.Sampling {
    var interval: Int {
        switch self {
        case .visible: 5
        case .closed: 30
        }
    }
}
