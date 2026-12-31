import Foundation

/// The lines jpy needs in a tool's own settings, and how they go in and out.
struct AgentHooks: Sendable {
    enum State: Equatable { case absent, partial, installed }

    struct Entry: Equatable, Sendable {
        var event: String
        var line: String
    }

    let tool: AgentTool
    let entries: [Entry]
    private let command: String

    /// `hearsInterrupts` needs a recent Claude Code. Older ones warn about events they do not know.
    init(tool: AgentTool, command: String, hearsInterrupts: Bool) {
        self.tool = tool
        self.command = command
        /// The tools ignore what a hook in the background says, so none of these can allow or deny anything.
        func entry(_ event: String, matcher: String? = nil) -> Entry {
            line(event, matcher: matcher, ending: #""timeout": 10, "async": true"#)
        }
        /// The tools never run these in the background. They have no say in anything either.
        func last(_ event: String) -> Entry { line(event, matcher: nil, ending: #""timeout": 1"#) }
        func line(_ event: String, matcher: String?, ending: String) -> Entry {
            let handler = #"{ "type": "command", "command": \#(Self.quoted(command)), \#(ending) }"#
            return Entry(event: event, line: "{ \(matcher.map { #""matcher": \#(Self.quoted($0)), "# } ?? "")\"hooks\": [\(handler)] }")
        }
        let shared = [entry("SessionStart"), entry("UserPromptSubmit"), entry("PermissionRequest"), entry("PostToolUse"), entry("Stop"), last("SessionEnd")]
        entries = switch tool {
        case .codex:
            shared + [last("Interrupt")]
        case .claude:
            shared + [
                entry("PostToolUseFailure"),
                entry("Notification", matcher: "permission_prompt|idle_prompt|elicitation_dialog|elicitation_url_dialog|elicitation_response|elicitation_complete"),
            ] + (hearsInterrupts ? [entry("StopFailure"), last("Interrupt")] : [])
        }
    }

    /// The same lines as a whole, for people who add them by hand and for a tool that has no settings file yet.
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

    /// Lines of an older jpy are replaced. Everything else keeps its place and its bytes. Pass nil when there is no file yet.
    func adding(to data: Data?) throws -> Data {
        guard let base = try data.flatMap(removing) else { return Data(text.utf8) }
        var text = try JSONText(base)
        for entry in entries {
            let name = Self.quoted(entry.event)
            guard let hooks = text.root["hooks"]?.value else {
                let (indent, step) = text.indents(in: text.root)
                let list = "\(name): [\n\(indent)\(step)\(step)\(entry.line)\n\(indent)\(step)]"
                try text.append("\"hooks\": {\n\(indent)\(step)\(list)\n\(indent)}", to: text.root)
                continue
            }
            guard hooks.kind == .object else { throw JSONText.Problem() }
            if let list = hooks[entry.event]?.value {
                guard list.kind == .array else { throw JSONText.Problem() }
                try text.append(entry.line, to: list)
            } else {
                let (indent, step) = text.indents(in: hooks)
                try text.append("\(name): [\n\(indent)\(step)\(entry.line)\n\(indent)]", to: hooks)
            }
        }
        return text.data
    }

    /// nil when jpy's lines were all there was. Containers that were there before stay, also empty ones.
    func removing(from data: Data) throws -> Data? {
        var text = try JSONText(data)
        guard text.root.kind == .object else { throw JSONText.Problem() }
        while let ours = try groups(in: text).last(where: \.isOurs), let hooks = text.root["hooks"]?.value,
              let event = hooks.items.firstIndex(where: { $0.key == ours.event }) {
            let list = hooks.items[event].value
            let handlers = ours.item.value["hooks"]?.value
            if let handlers, handlers.items.count > 1,
               let handler = handlers.items.firstIndex(where: { runsOurLine($0.value, in: text) }) {
                try text.remove(handler, from: handlers)
            } else if try !take(ours.index, from: list, in: &text), try !take(event, from: hooks, in: &text),
                      let index = text.root.items.firstIndex(where: { $0.key == "hooks" }), try !take(index, from: text.root, in: &text) {
                return nil
            }
        }
        return text.data
    }

    /// False when the container held nothing else and jpy made it, so it has to go too.
    private func take(_ index: Int, from container: JSONText.Value, in text: inout JSONText) throws -> Bool {
        if container.items.count > 1 {
            try text.remove(index, from: container)
        } else if text.wasEmpty(container) {
            try text.empty(container)
        } else { return false }
        return true
    }

    /// True for any line that runs jpy's script, also one somebody changed, which jpy does not take out by itself.
    func isMentioned(in data: Data) throws -> Bool {
        let text = try JSONText(data)
        return try groups(in: text).contains { group in
            group.item.value["hooks"]?.value.items.contains {
                self.command(of: $0.value, in: text).map { $0.contains("/jpy/agents/hook.pl") || $0.contains(command) } ?? false
            } ?? false
        }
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
        return hooks.items.flatMap { (event: JSONText.Item) -> [Group] in
            event.value.items.enumerated().map { (index: Int, item: JSONText.Item) -> Group in
                let handlers: [JSONText.Item] = item.value["hooks"]?.value.items ?? []
                return Group(event: event.key ?? "", index: index, item: item, isOurs: handlers.contains { runsOurLine($0.value, in: text) })
            }
        }
    }

    private func command(of handler: JSONText.Value, in text: JSONText) -> String? {
        handler["command"].flatMap { text.object($0.value) as? String }
    }

    /// Also the line of another version or of a home folder that has moved since. Extend this when the command changes.
    private func runsOurLine(_ handler: JSONText.Value, in text: JSONText) -> Bool {
        guard let found = command(of: handler, in: text) else { return false }
        return found == command
            || found.wholeMatch(of: #/\/usr\/bin\/perl '(?:[^']|'\\'')*\/jpy\/agents\/hook\.pl' (?:claude|codex) (?:>\/dev\/null 2>&1|2>\/dev\/null) \|\| :/#) != nil
    }

    private static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}
