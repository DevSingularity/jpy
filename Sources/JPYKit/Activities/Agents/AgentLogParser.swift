import Foundation

struct ClaudeUsageKey: Hashable, Sendable {
    let message: String
    let request: String?
}

struct CodexUsageKey: Hashable, Sendable {
    let date: Date
    let total: AgentTokens
}

struct CodexUsageSample: Sendable {
    enum Origin: Int, Sendable { case baseline, repeated, measured }

    let tokens: UInt64
    let origin: Origin

    static func preferred(_ first: Self, _ second: Self) -> Self {
        if first.origin != second.origin {
            return first.origin.rawValue > second.origin.rawValue ? first : second
        }
        return first.tokens >= second.tokens ? first : second
    }
}

enum AgentLogEntry {
    case claude(AgentUsage?, ClaudeUsageKey?, project: String?, verb: AgentVerb?)
    case codexUsage(Date, total: AgentTokens?, last: AgentTokens?, limits: AgentLimits?)
    case project(String)
    case verb(AgentVerb)
}

final class AgentLogParser {
    private let decoder = JSONDecoder()
    private let fractionalDate = ISO8601DateFormatter()
    private let wholeDate = ISO8601DateFormatter()
    private static let limitMarker = Data(#""rate_limits""#.utf8)
    private static let claudeMarkers = [Data(#""assistant""#.utf8)]
    private static let codexMarkers = [
        "token_count", "session_meta", "turn_context", "function_call",
        "custom_tool_call", "local_shell_call", "web_search_call", "mcp_tool_call",
    ].map { Data("\"\($0)\"".utf8) }

    init() {
        fractionalDate.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func parse(_ line: Data, tool: AgentTool) -> AgentLogEntry? {
        let markers = tool == .claude ? Self.claudeMarkers : Self.codexMarkers
        guard markers.contains(where: { line.range(of: $0) != nil }) else { return nil }
        switch tool {
        case .claude:
            guard let entry = try? decoder.decode(ClaudeEntry.self, from: line) else { return nil }
            let message = entry.message
            let project = entry.cwd.map { URL(fileURLWithPath: $0).lastPathComponent }
            let verb = message?.content?.compactMap(\.name).last.map(AgentVerb.init(tool:))
            guard let timestamp = entry.timestamp, let date = date(timestamp),
                  let id = message?.id, let tokens = message?.usage?.countedTokens else {
                return .claude(nil, nil, project: project, verb: verb)
            }
            let key = ClaudeUsageKey(message: id, request: entry.requestID)
            return .claude(AgentUsage(date: date, tokens: tokens), key, project: project, verb: verb)

        case .codex:
            guard let entry = try? decoder.decode(CodexEntry.self, from: line) else { return nil }
            switch entry.kind {
            case .usage(let timestamp, let payload):
                guard let date = date(timestamp) else { return nil }
                return .codexUsage(date, total: payload.info?.total, last: payload.info?.last, limits: payload.rateLimits?.limits)
            case .project(let cwd):
                return .project(URL(fileURLWithPath: cwd).lastPathComponent)
            case .verb(let verb):
                return .verb(verb)
            case .ignored:
                return nil
            }
        }
    }

    func codexLimits(_ line: Data) -> (date: Date, limits: AgentLimits)? {
        guard line.range(of: Self.limitMarker) != nil,
              let entry = try? decoder.decode(CodexLimitEntry.self, from: line),
              entry.type == "event_msg", entry.payload.type == "token_count",
              let date = date(entry.timestamp), let limits = entry.payload.rateLimits?.limits else { return nil }
        return (date, limits)
    }

    func claudeLimits(_ data: Data) throws -> AgentLimits {
        try decoder.decode(ClaudeLimits.self, from: data).limits
    }

    private func date(_ timestamp: String) -> Date? {
        fractionalDate.date(from: timestamp) ?? wholeDate.date(from: timestamp)
    }
}

private struct ClaudeEntry: Decodable {
    enum Kind: String, Decodable { case assistant }

    let type: Kind
    let timestamp: String?
    let cwd: String?
    let requestID: String?
    let message: Message?

    enum CodingKeys: String, CodingKey {
        case type, timestamp, cwd, message
        case requestID = "requestId"
    }

    struct Message: Decodable {
        let id: String?
        let usage: AgentClaudeTokens?
        let content: [Content]?

        enum CodingKeys: String, CodingKey { case id, usage, content }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decodeIfPresent(String.self, forKey: .id)
            usage = try? values.decode(AgentClaudeTokens.self, forKey: .usage)
            content = try? values.decode([Content].self, forKey: .content)
        }
    }

    struct Content: Decodable {
        let name: String?

        enum CodingKeys: String, CodingKey { case type, name }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            name = try values.decodeIfPresent(String.self, forKey: .type) == "tool_use"
                ? try values.decodeIfPresent(String.self, forKey: .name)
                : nil
        }
    }
}

private struct CodexEntry: Decodable {
    enum Kind {
        case usage(String, UsagePayload)
        case project(String)
        case verb(AgentVerb)
        case ignored
    }

    let kind: Kind

    enum CodingKeys: String, CodingKey { case type, timestamp, payload }
    enum PayloadKeys: String, CodingKey { case type, cwd, name }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let type = try values.decode(String.self, forKey: .type)
        switch type {
        case "event_msg":
            let payload = try values.nestedContainer(keyedBy: PayloadKeys.self, forKey: .payload)
            if try payload.decode(String.self, forKey: .type) == "token_count" {
                kind = .usage(try values.decode(String.self, forKey: .timestamp),
                              try values.decode(UsagePayload.self, forKey: .payload))
            } else {
                kind = .ignored
            }
        case "session_meta", "turn_context":
            let payload = try values.nestedContainer(keyedBy: PayloadKeys.self, forKey: .payload)
            if let cwd = try payload.decodeIfPresent(String.self, forKey: .cwd) {
                kind = .project(cwd)
            } else {
                kind = .ignored
            }
        case "response_item":
            let payload = try values.nestedContainer(keyedBy: PayloadKeys.self, forKey: .payload)
            switch try payload.decode(String.self, forKey: .type) {
            case "function_call", "custom_tool_call", "mcp_tool_call":
                let name = try payload.decodeIfPresent(String.self, forKey: .name)
                kind = .verb(name.map(AgentVerb.init(tool:)) ?? .running)
            case "local_shell_call":
                kind = .verb(.running)
            case "web_search_call":
                kind = .verb(.reading)
            default:
                kind = .ignored
            }
        default:
            kind = .ignored
        }
    }

    struct UsagePayload: Decodable {
        let info: UsageInfo?
        let rateLimits: CodexLimits?

        enum CodingKeys: String, CodingKey { case info; case rateLimits = "rate_limits" }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            info = try? values.decode(UsageInfo.self, forKey: .info)
            rateLimits = try? values.decode(CodexLimits.self, forKey: .rateLimits)
        }
    }

    struct UsageInfo: Decodable {
        let total: AgentTokens?
        let last: AgentTokens?

        enum CodingKeys: String, CodingKey {
            case total = "total_token_usage"
            case last = "last_token_usage"
        }
    }
}

private struct CodexLimitEntry: Decodable {
    let type: String
    let timestamp: String
    let payload: Payload

    struct Payload: Decodable {
        let type: String
        let rateLimits: CodexLimits?

        enum CodingKeys: String, CodingKey { case type; case rateLimits = "rate_limits" }
    }
}

private struct CodexLimits: Decodable {
    let primary: Window?
    let secondary: Window?

    var limits: AgentLimits {
        AgentLimits(
            fiveHour: primary?.limit(minutes: 300),
            weekly: secondary?.limit(minutes: 10_080)
        )
    }

    struct Window: Decodable {
        let usedPercent: Double?
        let windowMinutes: Int?
        let resetsAt: Double?

        enum CodingKeys: String, CodingKey {
            case usedPercent = "used_percent"
            case windowMinutes = "window_minutes"
            case resetsAt = "resets_at"
        }

        func limit(minutes: Int) -> AgentLimit? {
            guard windowMinutes == nil || windowMinutes == minutes else { return nil }
            return AgentLimit(usedPercent: usedPercent, resetEpoch: resetsAt)
        }
    }
}

private struct ClaudeLimits: Decodable {
    let fiveHour: Window?
    let sevenDay: Window?

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
    }

    var limits: AgentLimits { AgentLimits(fiveHour: fiveHour?.limit, weekly: sevenDay?.limit) }

    struct Window: Decodable {
        let usedPercentage: Double?
        let resetsAt: Double?

        enum CodingKeys: String, CodingKey {
            case usedPercentage = "used_percentage"
            case resetsAt = "resets_at"
        }

        var limit: AgentLimit? { AgentLimit(usedPercent: usedPercentage, resetEpoch: resetsAt) }
    }
}
