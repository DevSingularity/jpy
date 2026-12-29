import Foundation
import Observation

@MainActor @Observable
final class AgentsModel: ActivityModel {
    let preferences: Preferences
    private(set) var snapshots: [AgentTool: AgentSnapshot] = [:]
    private var compactTool: AgentTool?

    @ObservationIgnored private var reader: AgentsReader?
    @ObservationIgnored private var sampling: Task<Void, Never>?
    @ObservationIgnored private var compactExpiry: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var demo = false

    init(preferences: Preferences? = nil) { self.preferences = preferences ?? Preferences(defaults: nil) }

    var compact: CompactItem? {
        compactTool.map {
            CompactItem(activity: .agents, symbol: "terminal.fill", tint: Theme.violet, text: $0.title)
        }
    }

    func start() {
        guard !running, !demo else { return }
        running = true
        reschedule()
    }

    func setVisible(_ visible: Bool) {
        guard !demo, self.visible != visible else { return }
        self.visible = visible
        reschedule()
    }

    func loadDemo() {
        sampling?.cancel()
        compactExpiry?.cancel()
        demo = true

        let now = Date(timeIntervalSince1970: 1_788_279_600)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let codex: [UInt64] = [82, 131, 107, 214, 172, 0, 66, 199, 252, 161, 84, 291, 225, 143]
        let claude: [UInt64] = [65, 76, 135, 86, 141, 24, 0, 114, 174, 202, 108, 158, 239, 103]

        func snapshot(project: String, verb: AgentVerb, recent: Bool, used: Double, weekUsed: Double, usage: [UInt64]) -> AgentSnapshot {
            let limits = AgentLimits(
                fiveHour: AgentLimit(usedPercent: used, resetEpoch: now.timeIntervalSince1970 + 5_640),
                weekly: AgentLimit(usedPercent: weekUsed, resetEpoch: now.timeIntervalSince1970 + 316_800)
            )
            let session = AgentSession(modified: now.addingTimeInterval(recent ? -8 : -180), project: project, verb: verb)
            let history = AgentDay.history([], now: now, calendar: calendar)
            let days = zip(history, usage).map { AgentDay(date: $0.date, tokens: $1 * 1_000) }
            return AgentSnapshot(availability: .ready, session: session, limits: limits, days: days, now: now)
        }

        snapshots = [
            .codex: snapshot(project: "sample-project", verb: .reading, recent: true, used: 24, weekUsed: 38, usage: codex),
            .claude: snapshot(project: "sample-site", verb: .editing, recent: false, used: 57, weekUsed: 29, usage: claude),
        ]
        compactTool = .codex
    }

    private func reschedule() {
        sampling?.cancel()
        guard running || visible else { return }
        if reader == nil {
            let paths = AgentPaths.local(home: FileManager.default.homeDirectoryForCurrentUser,
                                         environment: ProcessInfo.processInfo.environment)
            reader = AgentsReader(paths: paths)
        }

        guard let reader else { return }
        let visible = self.visible
        sampling = Task(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                let now = Date()
                if visible {
                    let snapshots = await reader.refresh(now: now, calendar: .autoupdatingCurrent)
                    guard !Task.isCancelled, let self else { return }
                    self.snapshots = snapshots
                    self.updateCompact(snapshots.compactMapValues { $0.session?.modified })
                } else {
                    let writes = await reader.latestWrites(now: now)
                    guard !Task.isCancelled, let self else { return }
                    self.updateCompact(writes)
                }
                try? await Task.sleep(for: .seconds(visible ? 5 : 30))
            }
        }
    }

    private func updateCompact(_ writes: [AgentTool: Date]) {
        compactExpiry?.cancel()
        let now = Date()
        let newest = AgentTool.allCases.compactMap { tool in
            writes[tool].map { (tool, $0) }
        }.max { $0.1 < $1.1 }

        guard let (tool, modified) = newest, modified.timeIntervalSince(now) > -45 else {
            compactTool = nil
            return
        }

        compactTool = tool
        let remaining = modified.addingTimeInterval(45).timeIntervalSince(now)
        compactExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            self?.compactTool = nil
        }
    }
}
