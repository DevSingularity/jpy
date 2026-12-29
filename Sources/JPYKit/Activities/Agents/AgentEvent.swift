import CryptoKit
import Foundation

/// One hook call, reduced to the documented fields jpy uses. Prompts and replies are dropped here.
struct AgentEvent: Sendable {
    enum Kind: String, Sendable {
        case sessionStart = "SessionStart"
        case prompt = "UserPromptSubmit"
        case permission = "PermissionRequest"
        case notification = "Notification"
        case toolDone = "PostToolUse"
        case toolFailed = "PostToolUseFailure"
        case stop = "Stop"
        case stopFailure = "StopFailure"
        case interrupt = "Interrupt"
        case sessionEnd = "SessionEnd"
    }

    var tool: AgentTool
    var kind: Kind
    var session: String
    var folder = ""
    var request: AgentRequest?
    var notification: String?
    /// Types of the tasks still running when a turn stops.
    var background: [String] = []
    var host = AgentHost()

    var id: AgentSessionID { AgentSessionID(tool: tool, session: session) }

    init(tool: AgentTool, kind: Kind, session: String) {
        self.tool = tool
        self.kind = kind
        self.session = session
    }

    init?(tool: AgentTool, json: Data, host: AgentHost = AgentHost()) {
        guard let fields = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let kind = (fields["hook_event_name"] as? String).flatMap(Kind.init),
              let session = fields["session_id"] as? String, !session.isEmpty, session.utf8.count <= 200 else { return nil }
        self.init(tool: tool, kind: kind, session: session)
        self.host = host
        if let folder = fields["cwd"] as? String, folder.utf8.count <= Int(PATH_MAX) { self.folder = folder }
        notification = fields["notification_type"] as? String
        background = (fields["background_tasks"] as? [[String: Any]] ?? []).compactMap { $0["type"] as? String }
        guard [.permission, .toolDone, .toolFailed].contains(kind) else { return }
        guard let name = fields["tool_name"] as? String, !name.isEmpty else {
            if kind == .permission { return nil }
            return
        }
        request = AgentRequest(name: name, input: fields["tool_input"] ?? [String: Any](), withFields: kind == .permission)
    }
}

/// What a tool asks to do, complete.
struct AgentRequest: Equatable, Sendable {
    struct Field: Equatable, Sendable {
        var name: String
        var value: String
    }

    let name: String
    let fields: [Field]
    /// The same call has the same key when it asks and when it is done.
    let key: String

    init(name: String, input: Any, withFields: Bool = true) {
        self.name = name
        let whole = Self.json(input)
        key = SHA256.hash(data: Data("\(name)\n\(whole)".utf8)).map { String(format: "%02x", $0) }.joined()
        fields = withFields ? Self.fields(of: input) ?? [Field(name: "input", value: whole)] : []
    }

    private static func fields(of input: Any) -> [Field]? {
        guard let input = input as? [String: Any] else { return nil }
        let first = ["command", "file_path", "url"]
        let names = first.filter { input[$0] != nil } + input.keys.filter { !first.contains($0) }.sorted()
        return names.map { Field(name: $0, value: input[$0] as? String ?? json(input[$0] ?? "")) }
    }

    /// These need the choices only the terminal shows. The documentation says a plain allow does not answer them.
    private static let terminalOnly: Set<String> = ["AskUserQuestion", "ExitPlanMode"]
    static let readableLength = 20_000

    var isReadable: Bool { fields.reduce(0) { $0 + $1.name.utf8.count + $1.value.utf8.count } <= Self.readableLength }
    var canAnswer: Bool { isReadable && !fields.isEmpty && !Self.terminalOnly.contains(name) }

    private static func json(_ value: Any) -> String {
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes, .fragmentsAllowed]
        return (try? JSONSerialization.data(withJSONObject: value, options: options)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
