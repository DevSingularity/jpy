import Foundation

enum AgentDemo {
    static func snapshots() -> [AgentTool: AgentSnapshot] {
        let now = Date(timeIntervalSince1970: 1_788_279_600)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let codex: [UInt64] = [82, 131, 107, 214, 172, 0, 66, 199, 252, 161, 84, 291, 225, 143]
        let claude: [UInt64] = [65, 76, 135, 86, 141, 24, 0, 114, 174, 202, 108, 158, 239, 103]

        func snapshot(project: String, verb: AgentVerb, active: Bool, limit: AgentLimit?, week: AgentLimit?, usage: [UInt64]) -> AgentSnapshot {
            let session = AgentSession(modified: now.addingTimeInterval(active ? -8 : -180), project: project, verb: verb)
            let history = AgentDay.history([], now: now, calendar: calendar)
            let days = zip(history, usage).map { AgentDay(date: $0.date, tokens: $1 * 1_000) }
            return AgentSnapshot(availability: .ready, session: session,
                                 limits: AgentLimits(fiveHour: limit, weekly: week), days: days, now: now)
        }
        func limit(_ used: Double, resetsIn: TimeInterval) -> AgentLimit? {
            AgentLimit(usedPercent: used, resetEpoch: now.timeIntervalSince1970 + resetsIn)
        }

        return [
            .codex: snapshot(project: "sample-project", verb: .reading, active: true,
                             limit: limit(24, resetsIn: 5_640), week: limit(38, resetsIn: 316_800), usage: codex),
            .claude: snapshot(project: "sample-site", verb: .editing, active: false,
                              limit: limit(88, resetsIn: 14_400), week: limit(29, resetsIn: 28_800), usage: claude),
        ]
    }

    static func sessions(now: Date = .now) -> [LiveSession] {
        func session(_ tool: AgentTool, _ folder: String, _ phase: LiveSession.Phase, minutes: Double) -> LiveSession {
            LiveSession(id: AgentSessionID(tool: tool, session: folder), folder: "\(NSHomeDirectory())/Projects/\(folder)", host: AgentHost(),
                        phase: phase, since: now.addingTimeInterval(-minutes * 60), heard: now)
        }
        return [
            session(.claude, "sample-site", .working, minutes: 4),
            session(.codex, "sample-project", .working, minutes: 12),
            session(.claude, "field-notes", .finished, minutes: 26),
        ]
    }
}
