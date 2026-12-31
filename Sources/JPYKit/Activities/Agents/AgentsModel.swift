import AppKit
import Observation

@MainActor @Observable
final class AgentsModel: ActivityModel {
    enum Sampling: Equatable {
        case visible([AgentSource])
        case closed([AgentSource], includesLimits: Bool, includesRuns: Bool)
    }

    let preferences: Preferences
    private(set) var snapshots: [AgentSource: AgentSnapshot] = [:]
    private(set) var samplingMode: Sampling?
    private var compactData = AgentCompactData()
    private var now = Date.distantPast

    @ObservationIgnored private var reader: AgentsReader?
    @ObservationIgnored private var sampling: Task<Void, Never>?
    @ObservationIgnored private var compactExpiry: Task<Void, Never>?
    @ObservationIgnored private var watchingPreferences = false
    @ObservationIgnored private var running = false
    @ObservationIgnored private var visible = false
    /// Nobody can see the closed notch. What it said stays until somebody can.
    @ObservationIgnored private(set) var isResting = false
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

    /// Two sessions that report live, one of them with a question.
    func showDemoWaiting(in folder: String = "sample-site") {
        guard demo else { return }
        for (kind, folder, minutes) in [(AgentEvent.Kind.prompt, "sample-project", 12.0), (.permission, folder, 3)] {
            var event = AgentEvent(tool: kind == .prompt ? .codex : .claude, kind: kind, session: folder)
            event.folder = "/work/\(folder)"
            live.receive(event, now: now.addingTimeInterval(-minutes * 60))
        }
    }

    /// One of each state hooks can tell.
    func showDemoStates() {
        showDemoWaiting()
        let events: [(AgentEvent.Kind, String, Double)] = [(.permission, "sample-shop", 9), (.stop, "sample-api", 21), (.stopFailure, "sample-app", 75), (.sessionStart, "sample-docs", 80)]
        for (kind, folder, minutes) in events {
            var event = AgentEvent(tool: .claude, kind: kind, session: folder)
            event.folder = "/work/\(folder)"
            live.receive(event, now: now.addingTimeInterval(-minutes * 60))
            if folder == "sample-shop" { live.markSeen(event.id) }
        }
    }

    /// Codex used up, Claude Code about to be.
    func showDemoReached() {
        guard demo, let now = snapshots[.codex]?.now else { return }
        snapshots[.codex]?.limits.fiveHour = AgentLimit(remaining: 0, resetsAt: now + 4_320)
        snapshots[.claude]?.limits.fiveHour = AgentLimit(remaining: 0.12, resetsAt: now + 9_000)
        compactData.limits = snapshots.mapValues(\.limits)
    }

    /// Claude Code with several logins, all with the same numbers.
    func showDemoAccounts(_ names: [String]) {
        guard demo else { return }
        options.accounts = names.enumerated().map { AgentAccount(tool: .claude, folder: $0 == 0 ? nil : "/Sample/claude-\($0)", name: $1) }
        for source in options.sources(of: .claude) { snapshots[source] = snapshots[.claude] }
    }

    /// A folder that is no longer followed also loses jpy's lines.
    func removeAccount(_ source: AgentSource) {
        options.accounts.removeAll { $0.source == source }
        guard !demo, !options.sources(of: source.tool).contains(source) else { return }
        let file = live.helper.file(of: source)
        Task.detached { _ = try? file.remove() }
    }

    func copy(_ text: String) {
        guard !demo else { return }
        Clipboard.write { $0.setString(text, forType: .string) }
    }

    /// Selected, not opened, because opening some folders starts an app.
    func showFolder(_ path: String) {
        guard !demo else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private func observePreferences() {
        guard !watchingPreferences, !demo, running || visible else { return }
        watchingPreferences = true
        withObservationTracking {
            _ = (preferences.values, preferences.isNotchSeen)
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
        let sources = options.sources
        let mode: Sampling? = if demo { nil }
        else if visible { .visible(sources) }
        else if running, preferences.values.showsWhileClosed(.agents) {
            .closed(sources, includesLimits: options.compact.needsLimits, includesRuns: options.compact == .sessions || options.saysWhenDone)
        } else { nil }

        let rests = !visible && !preferences.isNotchSeen
        guard mode != samplingMode || rests != isResting else { return }
        sampling?.cancel()
        compactExpiry?.cancel()
        (samplingMode, isResting) = (mode, rests)
        guard let mode else {
            if !demo {
                compactData.writes = [:]
                compactData.runs = []
                doneNotices = AgentDoneNotices()
            }
            return
        }

        guard !rests else { return }
        if reader == nil {
            reader = AgentsReader(paths: .standard)
        }
        guard let reader else { return }

        sampling = Task(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                let measuredAt = Date()
                switch mode {
                case .visible(let sources):
                    let snapshots = await reader.refresh(now: measuredAt, calendar: .autoupdatingCurrent, sources: sources) { @MainActor [weak self] known in
                        guard !Task.isCancelled else { return }
                        self?.snapshots.merge(known) { _, current in current }
                    }
                    guard !Task.isCancelled, let self else { return }
                    self.snapshots.merge(snapshots) { _, current in current }
                    self.receive(AgentCompactData(writes: snapshots.compactMapValues { $0.session?.modified },
                                                  limits: snapshots.mapValues(\.limits), runs: snapshots.values.flatMap(\.runs)))
                case .closed(let sources, let includesLimits, let includesRuns):
                    let data = await reader.compactData(now: measuredAt, sources: sources, includesLimits: includesLimits, includesRuns: includesRuns)
                    guard !Task.isCancelled, let self else { return }
                    self.receive(data)
                }
                guard let wait = self?.interval(of: mode) else { return }
                try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(wait / 10))
            }
        }
    }

    private func interval(of mode: Sampling) -> Double {
        switch mode {
        case .visible: 5
        case .closed: preferences.savesPower ? 120 : 30
        }
    }

    private func receive(_ data: AgentCompactData) {
        compactData.writes = data.writes
        compactData.runs = data.runs
        compactData.limits.merge(data.limits) { _, current in current }
        now = Date()
        if options.warnsAboutLimits, var alert = alerts.next(limits: compactData.limits, sources: options.sources, now: now) {
            alert.name = options.title(of: alert.source)
            warn(.limit(alert))
        } else {
            sayWhenDone()
        }
        scheduleCompactExpiry()
    }

    private func sayWhenDone() {
        guard options.saysWhenDone else { return doneNotices = AgentDoneNotices() }
        guard let run = doneNotices.next(compactData.runs, now: now) else { return }
        warn(.done(options.title(of: run.source), project: options.showsProject ? run.project : nil))
    }

    private func scheduleCompactExpiry() {
        compactExpiry?.cancel()
        guard !demo, !isResting, samplingMode != nil, preferences.values.showsWhileClosed(.agents) else { return }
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
