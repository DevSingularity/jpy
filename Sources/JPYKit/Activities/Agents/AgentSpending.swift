import Foundation

/// Tokens counted once, although copied sessions repeat them, with the log each came from.
struct AgentCount<Log> {
    var usage: AgentUsage
    var log: Log
}

extension AgentUsage {
    /// Logs must come oldest first.
    static func counted<Log>(_ logs: [(log: Log, state: AgentLogState)], tool: AgentTool, since: Date = .distantPast) -> [AgentCount<Log>] {
        switch tool {
        case .claude:
            var usage: [ClaudeUsageKey: AgentCount<Log>] = [:]
            for (log, state) in logs {
                usage.merge(state.claudeUsage.lazy.filter { $0.value.date >= since }.map { ($0.key, AgentCount(usage: $0.value, log: log)) }) {
                    $0.usage.date > $1.usage.date ? $0 : $1
                }
            }
            return Array(usage.values)
        case .codex:
            // Bucket cumulative changes by event day, falling back to last usage at a new or reset baseline. Match replayed rows by original timestamp and total, preferring observations with a known preceding total.
            var unique: [CodexUsageKey: (sample: CodexUsageSample, log: Log)] = [:]
            for (log, state) in logs {
                unique.merge(state.codexUsage.lazy.filter { $0.key.date >= since }.map { ($0.key, ($0.value, log)) }) {
                    CodexUsageSample.preferred($0.sample, $1.sample) == $0.sample ? $0 : $1
                }
            }
            return unique.compactMap { key, value in
                value.sample.origin == .repeated ? nil : AgentCount(usage: AgentUsage(date: key.date, tokens: value.sample.tokens), log: value.log)
            }
        }
    }
}

/// Which projects the tokens of the current limit went to.
struct AgentSpending: Equatable, Sendable {
    struct Share: Identifiable, Equatable, Sendable {
        /// nil when the log does not name one.
        let project: String?
        let part: Double
        var id: String { project ?? "" }
    }

    /// The start of the 5-hour limit, or of today when there is none.
    let since: Date
    let isLimit: Bool
    /// Largest first.
    let shares: [Share]

    init(since: Date, isLimit: Bool, tokens: [(project: String?, tokens: UInt64)]) {
        self.since = since
        self.isLimit = isLimit
        let sums = tokens.reduce(into: [String?: Double]()) { $0[$1.project, default: 0] += Double($1.tokens) }
        let total = sums.values.reduce(0, +)
        shares = total == 0 ? [] : sums.map { Share(project: $0.key, part: $0.value / total) }
            .sorted { ($1.part, $0.id) < ($0.part, $1.id) }
    }

    /// The largest ones, and what is left in one line, so nothing goes missing.
    func rows(_ limit: Int) -> [(name: String, part: Double)] {
        let named = shares.map { (name: $0.project ?? "Unknown folder", part: $0.part) }
        guard named.count > limit else { return named }
        let rest = named.dropFirst(limit - 1)
        return named.prefix(limit - 1) + [(name: "\(rest.count) more", part: rest.reduce(0) { $0 + $1.part })]
    }
}

/// Where a session works.
enum AgentFolder {
    /// Claude Code goes into subfolders while it works, but names the folder of its logs after the one it began in.
    static func start(of folder: String?, log: URL, tool: AgentTool) -> String? {
        guard let folder, tool == .claude else { return folder }
        let names = log.pathComponents
        var path = folder
        while path.count > 1 {
            if names.contains(path.replacing(#/[^A-Za-z0-9]/#, with: "-")) { return path }
            path = (path as NSString).deletingLastPathComponent
        }
        return folder
    }

    static func name(_ folder: String) -> String { UntrustedText.name(URL(fileURLWithPath: folder).lastPathComponent) }
}
