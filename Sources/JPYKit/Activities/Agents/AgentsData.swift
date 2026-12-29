import Foundation

enum AgentTool: String, CaseIterable, Sendable {
    case codex, claude

    var title: String { self == .codex ? "Codex" : "Claude" }
    var executable: String { rawValue }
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

struct AgentLimit: Sendable, Equatable {
    let remaining: Double
    let resetsAt: Date

    init?(usedPercent: Double?, resetEpoch: Double?) {
        guard let usedPercent, usedPercent.isFinite, (0...100).contains(usedPercent),
              let resetEpoch, resetEpoch.isFinite, resetEpoch > 0 else { return nil }
        remaining = 1 - usedPercent / 100
        resetsAt = Date(timeIntervalSince1970: resetEpoch)
    }

    func isExpired(at now: Date) -> Bool { now >= resetsAt }
}

struct AgentLimits: Sendable {
    var fiveHour: AgentLimit?
    var weekly: AgentLimit?
}

struct AgentUsage: Sendable {
    let date: Date
    let tokens: UInt64
}

struct AgentDay: Identifiable, Sendable {
    let date: Date
    var tokens: UInt64?

    var id: Date { date }

    static func history(_ usage: some Sequence<AgentUsage>, now: Date, calendar: Calendar) -> [Self] {
        let today = calendar.startOfDay(for: now)
        let dates = (0..<14).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        var totals: [Date: UInt64] = [:]
        for entry in usage where entry.date <= now {
            let day = calendar.startOfDay(for: entry.date)
            guard let first = dates.first, day >= first else { continue }
            totals[day] = (totals[day] ?? 0).addingTokens(entry.tokens)
        }
        return dates.map { Self(date: $0, tokens: totals[$0]) }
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

    private init(input: UInt64, cache: UInt64, output: UInt64) {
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
    var now = Date.distantPast
    var incomplete = false
    var limitsUnreadable = false
}
