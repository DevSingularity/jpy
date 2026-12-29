import Foundation

/// The lines jpy needs in a tool's own settings, and how they go in and out.
struct AgentHooks: Sendable {
    enum State: Equatable { case absent, partial, installed }

    struct Entry: Equatable, Sendable {
        var event: String
        var line: String
    }

    let entries: [Entry]
    private let command: String

    /// `hearsInterrupts` needs a recent Claude Code. Older ones warn about events they do not know.
    init(tool: AgentTool, command: String, hearsInterrupts: Bool) {
        self.command = command
        func entry(_ event: String, matcher: String? = nil, seconds: Int = 10, waits: Bool = false) -> Entry {
            let handler = #"{ "type": "command", "command": \#(Self.quoted(command)), "timeout": \#(seconds)\#(waits ? "" : #", "async": true"#) }"#
            return Entry(event: event, line: "{ \(matcher.map { #""matcher": \#(Self.quoted($0)), "# } ?? "")\"hooks\": [\(handler)] }")
        }
        let shared = [
            entry("SessionStart"),
            entry("UserPromptSubmit"),
            // Longer than jpy ever waits, so jpy gives up first and without an error.
            entry("PermissionRequest", seconds: 70, waits: true),
            entry("PostToolUse"),
            entry("Stop"),
            entry("SessionEnd", seconds: 1, waits: true),
        ]
        entries = switch tool {
        case .codex:
            shared + [entry("Interrupt", seconds: 1, waits: true)]
        case .claude:
            shared + [
                entry("PostToolUseFailure"),
                entry("Notification", matcher: "permission_prompt|idle_prompt|elicitation_dialog|elicitation_url_dialog|elicitation_response|elicitation_complete"),
            ] + (hearsInterrupts ? [entry("StopFailure"), entry("Interrupt")] : [])
        }
    }

    /// The same lines as a whole, for people who add them by hand.
    var text: String {
        let events = entries.map { "    \(Self.quoted($0.event)): [\n      \($0.line)\n    ]" }
        return "{\n  \"hooks\": {\n\(events.joined(separator: ",\n"))\n  }\n}\n"
    }

    func state(of data: Data) throws -> State {
        let text = try JSONText(data)
        guard text.root.kind == .object else { throw JSONText.Problem() }
        let found = try groups(in: text).filter(\.isOurs)
        if found.isEmpty { return .absent }
        let isComplete = found.count == entries.count && entries.allSatisfy { entry in
            let line = try? JSONSerialization.jsonObject(with: Data(entry.line.utf8)) as? NSDictionary
            return found.contains { $0.event == entry.event && line?.isEqual(text.object($0.item.value)) == true }
        }
        return isComplete ? .installed : .partial
    }

    /// Lines of an older jpy are replaced. Everything else keeps its place and its bytes.
    func adding(to data: Data) throws -> Data {
        var text = try JSONText(try removing(from: data))
        for entry in entries {
            if text.root["hooks"] == nil { try text.append(#""hooks": {}"#, to: text.root) }
            guard let hooks = text.root["hooks"]?.value, hooks.kind == .object else { throw JSONText.Problem() }
            if hooks[entry.event] == nil { try text.append("\(Self.quoted(entry.event)): []", to: hooks) }
            guard let list = text.root["hooks"]?.value[entry.event]?.value, list.kind == .array else { throw JSONText.Problem() }
            try text.append(entry.line, to: list)
        }
        return text.data
    }

    func removing(from data: Data) throws -> Data {
        var text = try JSONText(data)
        guard text.root.kind == .object else { throw JSONText.Problem() }
        while let ours = try groups(in: text).last(where: \.isOurs), let hooks = text.root["hooks"]?.value,
              let event = hooks.items.firstIndex(where: { $0.key == ours.event }) {
            let list = hooks.items[event].value
            let handlers = ours.item.value["hooks"]?.value
            if let handlers, handlers.items.count > 1,
               let handler = handlers.items.firstIndex(where: { isOurs($0.value, in: text) }) {
                try text.remove(handler, from: handlers)
            } else if list.items.count > 1 {
                try text.remove(ours.index, from: list)
            } else if hooks.items.count > 1 {
                try text.remove(event, from: hooks)
            } else if let index = text.root.items.firstIndex(where: { $0.key == "hooks" }) {
                try text.remove(index, from: text.root)
            }
        }
        return text.data
    }

    private struct Group {
        var event: String
        var index: Int
        var item: JSONText.Item
        var isOurs: Bool
    }

    private func groups(in text: JSONText) throws -> [Group] {
        guard let hooks = text.root["hooks"]?.value else { return [] }
        guard hooks.kind == .object else { throw JSONText.Problem() }
        return hooks.items.flatMap { event in
            event.value.items.enumerated().map { index, item in
                let isOurs = item.value["hooks"]?.value.items.contains { isOurs($0.value, in: text) } ?? false
                return Group(event: event.key ?? "", index: index, item: item, isOurs: isOurs)
            }
        }
    }

    private func isOurs(_ handler: JSONText.Value, in text: JSONText) -> Bool {
        handler["command"].flatMap { text.object($0.value) as? String } == command
    }

    private static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}
