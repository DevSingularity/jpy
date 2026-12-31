import Foundation

enum AgentTool: String, CaseIterable, Codable, Sendable {
    case codex, claude

    var title: String { self == .codex ? "Codex" : "Claude" }
    var executable: String { rawValue }
    /// Where it keeps its folder, unless somebody moved it.
    var usualFolder: String { self == .codex ? ".codex" : ".claude" }
    var sessionsFolder: String { self == .codex ? "sessions" : "projects" }
}

/// The folder one login of a tool keeps everything in. nil is the usual one.
struct AgentSource: Hashable, Sendable {
    var tool: AgentTool
    var folder: String?

    static let codex = Self(tool: .codex), claude = Self(tool: .claude)
}

/// A folder people chose, with the name they gave it.
struct AgentAccount: Codable, Equatable, Identifiable, Sendable {
    static let nameLimit = 14

    var tool: AgentTool
    var folder: String?
    var name = ""

    var source: AgentSource { AgentSource(tool: tool, folder: folder) }
    var id: AgentSource { source }
}

enum AgentVerb: String, Sendable {
    case reading = "Reading"
    case editing = "Editing"
    case running = "Running"
    case thinking = "Thinking"

    init(tool name: String) {
        let name = name.lowercased()
        if ["edit", "write", "patch", "replace", "move_file", "create_file"].contains(where: name.contains) {
            self = .editing
        } else if ["read", "search", "grep", "glob", "list_", "fetch", "browse"].contains(where: name.contains) {
            self = .reading
        } else if ["think", "plan", "reason"].contains(where: name.contains) {
            self = .thinking
        } else {
            self = .running
        }
    }
}

struct AgentSession: Sendable {
    var modified: Date
    var project: String?
    var verb: AgentVerb = .thinking

    var workingUntil: Date { modified.addingTimeInterval(45) }
}

enum AgentLimitWindow: Hashable, CaseIterable, Sendable {
    case fiveHour, weekly

    var duration: TimeInterval { self == .fiveHour ? 5 * 3_600 : 7 * 86_400 }
}

struct AgentLimit: Sendable, Equatable {
    let remaining: Double
    let resetsAt: Date

    init(remaining: Double, resetsAt: Date) {
        self.remaining = remaining
        self.resetsAt = resetsAt
    }

    init?(usedPercent: Double?, resetEpoch: Double?) {
        guard let usedPercent, usedPercent.isFinite, (0...100).contains(usedPercent),
              // Up to the year 9999. The minutes to a later one do not fit in a number.
              let resetEpoch, resetEpoch > 0, resetEpoch < 253_402_300_800 else { return nil }
        remaining = 1 - usedPercent / 100
        resetsAt = Date(timeIntervalSince1970: resetEpoch)
    }

    func isExpired(at now: Date) -> Bool { now >= resetsAt }

    func evenPace(at now: Date, for window: AgentLimitWindow) -> Double? {
        let timeLeft = resetsAt.timeIntervalSince(now)
        guard timeLeft > 0, timeLeft <= window.duration else { return nil }
        return timeLeft / window.duration
    }

    func projectedRunout(at now: Date, in window: AgentLimitWindow) -> Date? {
        guard let pace = evenPace(at: now, for: window), pace < 1, remaining < pace else { return nil }
        let start = resetsAt.addingTimeInterval(-window.duration)
        return start.addingTimeInterval(now.timeIntervalSince(start) / (1 - remaining))
    }

    func resetsSoonWithMostUnused(at now: Date) -> Bool {
        let timeLeft = resetsAt.timeIntervalSince(now)
        return timeLeft > 0 && timeLeft <= 86_400 && remaining > 0.5
    }
}

struct AgentLimits: Sendable, Equatable {
    var fiveHour: AgentLimit?
    var weekly: AgentLimit?

    subscript(window: AgentLimitWindow) -> AgentLimit? { window == .fiveHour ? fiveHour : weekly }
}

struct AgentUsage: Sendable, Equatable {
    let date: Date
    let tokens: UInt64
}

struct AgentDay: Identifiable, Sendable, Equatable {
    let date: Date
    /// nil when nothing was used, or not known yet.
    var tokens: UInt64?
    var isRead = true

    var id: Date { date }

    /// Days are read from today backwards, so the known ones are the latest.
    static func span(_ days: [Self]) -> String {
        let known = days.filter(\.isRead).count
        return known == 1 ? "Today" : "\(known) days"
    }

    static func total(_ days: [Self]) -> UInt64? {
        let counts = days.compactMap(\.tokens)
        return counts.isEmpty ? nil : counts.reduce(0) { $0.addingTokens($1) }
    }

    /// Logs last written before `unread` may still add to earlier days, so those stay open.
    static func history(_ usage: some Sequence<AgentUsage>, now: Date, calendar: Calendar, unread: Date? = nil) -> [Self] {
        let today = calendar.startOfDay(for: now)
        let dates = (0..<14).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        var totals: [Date: UInt64] = [:]
        for entry in usage where entry.date <= now {
            let day = calendar.startOfDay(for: entry.date)
            guard let first = dates.first, day >= first else { continue }
            totals[day] = (totals[day] ?? 0).addingTokens(entry.tokens)
        }
        return dates.map { day in
            let isRead = unread.map { $0 < day } ?? true
            return Self(date: day, tokens: isRead ? totals[day] : nil, isRead: isRead)
        }
    }
}

extension UInt64 {
    fileprivate func addingTokens(_ count: UInt64) -> UInt64 {
        let (sum, overflow) = addingReportingOverflow(count)
        return overflow ? .max : sum
    }
}

struct AgentTokens: Decodable, Hashable, Sendable {
    let input: UInt64
    let cache: UInt64
    let output: UInt64

    enum CodingKeys: String, CodingKey {
        case input = "input_tokens"
        case cache = "cached_input_tokens"
        case output = "output_tokens"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        input = try values.decode(UInt64.self, forKey: .input)
        cache = try values.decodeIfPresent(UInt64.self, forKey: .cache) ?? 0
        output = try values.decode(UInt64.self, forKey: .output)
    }

    init(input: UInt64, cache: UInt64, output: UInt64) {
        self.input = input
        self.cache = cache
        self.output = output
    }

    var countedTokens: UInt64 { (input - min(input, cache)).addingTokens(output) }

    func increase(over previous: Self) -> Self? {
        guard input >= previous.input, cache >= previous.cache, output >= previous.output else { return nil }
        return Self(input: input - previous.input, cache: cache - previous.cache, output: output - previous.output)
    }
}

struct AgentClaudeTokens: Decodable {
    let countedTokens: UInt64

    enum CodingKeys: String, CodingKey {
        case input = "input_tokens"
        case writes = "cache_creation_input_tokens"
        case output = "output_tokens"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let input = try values.decode(UInt64.self, forKey: .input)
        let writes = try values.decodeIfPresent(UInt64.self, forKey: .writes) ?? 0
        let output = try values.decode(UInt64.self, forKey: .output)
        countedTokens = input.addingTokens(writes).addingTokens(output)
    }
}

struct AgentSnapshot: Sendable {
    enum Availability: Sendable { case loading, missing, ready, unreadable }

    var availability: Availability = .loading
    var session: AgentSession?
    var limits = AgentLimits()
    var days: [AgentDay] = []
    var runs: [AgentRun] = []
    var spending: AgentSpending?
    var now = Date.distantPast
    var incomplete = false
    var limitsUnreadable = false
}
