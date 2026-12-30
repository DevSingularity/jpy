import Foundation

enum AgentDemo {
    static func snapshots() -> [AgentSource: AgentSnapshot] {
        let now = Date(timeIntervalSince1970: 1_788_279_600)
        let calendar = Calendar.gregorian(in: .gmt)
        let codex: [UInt64] = [82, 131, 107, 214, 172, 0, 66, 199, 252, 161, 84, 291, 225, 143]
        let claude: [UInt64] = [65, 76, 135, 86, 141, 24, 0, 114, 174, 202, 108, 158, 239, 103]

        func snapshot(project: String, verb: AgentVerb, active: Bool, runs: [AgentRun], limit: AgentLimit?, week: AgentLimit?, usage: [UInt64], projects: [(String?, UInt64)]) -> AgentSnapshot {
            let session = AgentSession(modified: now.addingTimeInterval(active ? -8 : -180), project: project, verb: verb)
            let history = AgentDay.history([], now: now, calendar: calendar)
            let days = zip(history, usage).map { AgentDay(date: $0.date, tokens: $1 * 1_000) }
            return AgentSnapshot(availability: .ready, session: session,
                                 limits: AgentLimits(fiveHour: limit, weekly: week), days: days, runs: runs,
                                 spending: AgentSpending(since: limit.map { $0.resetsAt.addingTimeInterval(-5 * 3_600) } ?? now, isLimit: limit != nil, tokens: projects), now: now)
        }
        func run(_ source: AgentSource, _ project: String, minutes: Double, isQuiet: Bool = false) -> AgentRun {
            let date = now.addingTimeInterval(-minutes * 60)
            return AgentRun(id: project, source: source, project: project, turn: AgentTurn(isQuiet ? .answered(600) : .began, at: date), lastWrite: now, folder: "/Projects/\(project)", session: "00000000-0000-4000-8000-000000000000")
        }
        func limit(_ used: Double, resetsIn: TimeInterval) -> AgentLimit? {
            AgentLimit(usedPercent: used, resetEpoch: now.timeIntervalSince1970 + resetsIn)
        }

        return [
            .codex: snapshot(project: "sample-project", verb: .reading, active: true, runs: [run(.codex, "sample-project", minutes: 12)],
                             limit: limit(24, resetsIn: 5_640), week: limit(38, resetsIn: 316_800), usage: codex,
                             projects: [("sample-project", 96), ("sample-site", 31), ("field-notes", 16)]),
            .claude: snapshot(project: "sample-site", verb: .editing, active: false,
                              runs: [run(.claude, "sample-site", minutes: 4), run(.claude, "field-notes", minutes: 26, isQuiet: true)],
                              limit: limit(88, resetsIn: 14_400), week: limit(29, resetsIn: 28_800), usage: claude,
                              projects: [("sample-site", 61), ("sample-project", 24), ("field-notes", 11), ("release-tools", 5), ("notes-archive", 2)]),
        ]
    }
}
