import CryptoKit
import Foundation

/// One hook call, reduced to the documented fields jpy uses. Prompts, replies and commands are dropped here.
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
    /// A fingerprint of what a tool is asked to do: the same when it asks and when it is done.
    var call: String?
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
        guard [.permission, .toolDone, .toolFailed].contains(kind), let name = fields["tool_name"] as? String else { return }
        // Codex says why it asks only in the question, and Claude Code adds what was chosen to the answer.
        let input = (fields["tool_input"] as? [String: Any] ?? [:]).filter { !["description", "answers", "annotations"].contains($0.key) }
        call = Self.call(name, input: input)
    }

    static func call(_ name: String, input: Any) -> String {
        let whole = (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
        return SHA256.hash(data: Data("\(name)\n".utf8) + whole).map { String(format: "%02x", $0) }.joined()
    }
}
