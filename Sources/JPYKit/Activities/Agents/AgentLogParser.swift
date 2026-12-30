import Foundation

struct ClaudeUsageKey: Hashable, Sendable {
    let hash: UInt64

    init(hash: UInt64) { self.hash = hash }
    init(message: String, request: String?) { hash = StableHash.of(message, request) }
}

struct CodexUsageKey: Hashable, Sendable {
    let date: Date
    let total: AgentTokens
}

struct CodexUsageSample: Sendable, Equatable {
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
    case claude(AgentUsage?, ClaudeUsageKey?, project: String?, verb: AgentVerb?, turn: AgentTurnMark, at: Date?)
    case turn(AgentTurnMark, at: Date)
    case thread(id: UInt64, parent: UInt64?, project: String?)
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
    /// Logs run to hundreds of megabytes, so turns are looked for only where a line begins.
    private static let turnMarkers: [AgentTool: [Data]] = [
        .claude: [Data(#""user""#.utf8)],
        .codex: ["task_started", "task_complete", "turn_aborted"].map { Data("\"\($0)\"".utf8) },
    ]
    private static let resultMarker = Data(#""tool_use_id""#.utf8)
    private static let lineStart = 600
    private static let codexMarkers = [
        "token_count", "session_meta", "turn_context", "function_call",
        "custom_tool_call", "local_shell_call", "web_search_call", "mcp_tool_call",
    ].map { Data("\"\($0)\"".utf8) }

    init() {
        fractionalDate.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func parse(_ line: Data, tool: AgentTool) -> AgentLogEntry? {
        if tool == .codex, !Self.mayMatter(line) { return nil }
        let markers = tool == .claude ? Self.claudeMarkers : Self.codexMarkers
        let start = line.prefix(Self.lineStart)
        guard markers.contains(where: { line.range(of: $0) != nil })
                || Self.turnMarkers[tool, default: []].contains(where: { start.range(of: $0) != nil }) else { return nil }
        switch tool {
        case .claude:
            if start.range(of: Self.claudeMarkers[0]) == nil, start.range(of: Self.resultMarker) != nil { return nil }
            guard let entry = try? decoder.decode(ClaudeEntry.self, from: line) else {
                guard let prompt = try? decoder.decode(ClaudePrompt.self, from: line), let mark = prompt.mark,
                      let date = date(prompt.timestamp) else { return nil }
                return .turn(mark, at: date)
            }
            let message = entry.message
            let project = entry.cwd.map(Self.project)
            let turn = message?.turn ?? .worked
            let verb = message?.content?.compactMap(\.name).last.map(AgentVerb.init(tool:))
            guard let timestamp = entry.timestamp, let date = date(timestamp),
                  let id = message?.id, let tokens = message?.usage?.countedTokens else {
                return .claude(nil, nil, project: project, verb: verb, turn: turn, at: entry.timestamp.flatMap(self.date))
            }
            let key = ClaudeUsageKey(message: id, request: entry.requestID)
            return .claude(AgentUsage(date: date, tokens: tokens), key, project: project, verb: verb, turn: turn, at: date)

        case .codex:
            guard let entry = try? decoder.decode(CodexEntry.self, from: line) else { return nil }
            switch entry.kind {
            case .usage(let timestamp, let payload):
                guard let date = date(timestamp) else { return nil }
                return .codexUsage(date, total: payload.info?.total, last: payload.info?.last, limits: payload.rateLimits?.limits)
            case .project(let cwd):
                return .project(Self.project(cwd))
            case .thread(let id, let parent, let cwd):
                return .thread(id: StableHash.of(id), parent: parent.map { StableHash.of($0) }, project: cwd.map(Self.project))
            case .turn(let timestamp, let mark):
                return date(timestamp).map { .turn(mark, at: $0) }
            case .verb(let verb):
                return .verb(verb)
            case .ignored:
                return nil
            }
        }
    }

    /// Codex starts a line with its time and type. When both types are plain to see, most lines need no further look.
    private static func mayMatter(_ line: Data) -> Bool {
        line.withUnsafeBytes { bytes in
            let start = bytes.prefix(200)
            // The first type is the line's own only while no other object has begun.
            guard start.first == UInt8(ascii: "{"), let type = word(after: Self.typeKey, in: start, from: 1, before: UInt8(ascii: "{")) else { return true }
            switch bytes[type] {
            case let name where name.elementsEqual("event_msg".utf8):
                guard let inner = payloadType(in: start, from: type.upperBound) else { return true }
                return ["token_count", "task_started", "task_complete", "turn_aborted"].contains { bytes[inner].elementsEqual($0.utf8) }
            case let name where name.elementsEqual("response_item".utf8):
                guard let inner = payloadType(in: start, from: type.upperBound) else { return true }
                return ["function_call", "custom_tool_call", "local_shell_call", "web_search_call", "mcp_tool_call"].contains { bytes[inner].elementsEqual($0.utf8) }
            case let name:
                return ["session_meta", "turn_context"].contains { name.elementsEqual($0.utf8) }
            }
        }
    }

    private static let typeKey = Array(#""type":""#.utf8)
    private static let payloadKey = Array(#"","payload":{"type":""#.utf8)

    private static func payloadType(in bytes: Slice<UnsafeRawBufferPointer>, from position: Int) -> Range<Int>? {
        guard bytes[position...].starts(with: payloadKey) else { return nil }
        return name(in: bytes, from: position + payloadKey.count)
    }

    private static func word(after key: [UInt8], in bytes: Slice<UnsafeRawBufferPointer>, from start: Int, before stop: UInt8) -> Range<Int>? {
        var position = start
        while position < bytes.endIndex, bytes[position] != stop {
            if bytes[position] == key[0], bytes[position...].starts(with: key) { return name(in: bytes, from: position + key.count) }
            position += 1
        }
        return nil
    }

    private static func name(in bytes: Slice<UnsafeRawBufferPointer>, from start: Int) -> Range<Int>? {
        guard start < bytes.endIndex, let end = bytes[start...].firstIndex(of: UInt8(ascii: "\"")) else { return nil }
        return start..<end
    }

    private static func project(_ folder: String) -> String {
        UntrustedText.name(URL(fileURLWithPath: folder).lastPathComponent)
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

    func date(_ timestamp: String) -> Date? {
        AgentTimestamp.date(timestamp) ?? fractionalDate.date(from: timestamp) ?? wholeDate.date(from: timestamp)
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
        let stopReason: String?

        enum CodingKeys: String, CodingKey { case id, usage, content; case stopReason = "stop_reason" }

        var turn: AgentTurnMark {
            switch stopReason {
            case "end_turn": .answered(nil)
            case nil, "tool_use", "pause_turn": .worked
            default: .stopped
            }
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decodeIfPresent(String.self, forKey: .id)
            usage = try? values.decode(AgentClaudeTokens.self, forKey: .usage)
            content = try? values.decode([Content].self, forKey: .content)
            stopReason = try? values.decode(String.self, forKey: .stopReason)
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

/// What a person typed. Claude Code files its own notes under the same type.
private struct ClaudePrompt: Decodable {
    enum Kind: String, Decodable { case user }

    let type: Kind
    let timestamp: String
    let isMeta: Bool?
    let isCompactSummary: Bool?
    let message: Message

    struct Message: Decodable {
        /// nil when this is a tool's result.
        let start: String?

        enum CodingKeys: String, CodingKey { case content }
        private struct Part: Decodable { let type: String; let text: String? }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            if let text = try? values.decode(String.self, forKey: .content) {
                start = String(text.prefix(40))
            } else {
                let parts = try values.decode([Part].self, forKey: .content)
                start = parts.contains { $0.type == "tool_result" } ? nil : String((parts.lazy.compactMap(\.text).first ?? "").prefix(40))
            }
        }
    }

    var mark: AgentTurnMark? {
        guard isMeta != true, isCompactSummary != true, let start = message.start else { return nil }
        if start.hasPrefix("[Request interrupted") { return .stopped }
        // Local commands and notes from background tasks come in tags. If they start work, the next line shows it.
        return start.hasPrefix("<") ? nil : .began
    }
}

private struct CodexEntry: Decodable {
    enum Kind {
        case thread(id: String, parent: String?, cwd: String?)
        case turn(String, AgentTurnMark)
        case usage(String, UsagePayload)
        case project(String)
        case verb(AgentVerb)
        case ignored
    }

    let kind: Kind

    enum CodingKeys: String, CodingKey { case type, timestamp, payload }
    enum PayloadKeys: String, CodingKey { case type, cwd, name, id, error; case parent = "parent_thread_id"; case duration = "duration_ms" }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let type = try values.decode(String.self, forKey: .type)
        switch type {
        case "event_msg":
            let payload = try values.nestedContainer(keyedBy: PayloadKeys.self, forKey: .payload)
            let timestamp = try values.decode(String.self, forKey: .timestamp)
            switch try payload.decode(String.self, forKey: .type) {
            case "token_count":
                kind = .usage(timestamp, try values.decode(UsagePayload.self, forKey: .payload))
            case "task_started":
                kind = .turn(timestamp, .began)
            case "task_complete":
                let hasFailed = payload.contains(.error) && (try? payload.decodeNil(forKey: .error)) != true
                kind = .turn(timestamp, hasFailed ? .stopped : .answered((try? payload.decode(Double.self, forKey: .duration)).map { $0 / 1_000 }))
            case "turn_aborted":
                kind = .turn(timestamp, .stopped)
            default:
                kind = .ignored
            }
        case "session_meta":
            let payload = try values.nestedContainer(keyedBy: PayloadKeys.self, forKey: .payload)
            let cwd = try payload.decodeIfPresent(String.self, forKey: .cwd)
            if let id = try payload.decodeIfPresent(String.self, forKey: .id) {
                kind = .thread(id: id, parent: try payload.decodeIfPresent(String.self, forKey: .parent), cwd: cwd)
            } else {
                kind = cwd.map(Kind.project) ?? .ignored
            }
        case "turn_context":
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

    /// Codex also reports plans without any window. Those must not replace the limits that count.
    var limits: AgentLimits? {
        let limits = AgentLimits(fiveHour: primary?.limit(minutes: 300), weekly: secondary?.limit(minutes: 10_080))
        return limits == AgentLimits() ? nil : limits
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
