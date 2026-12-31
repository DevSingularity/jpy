import Darwin
import Foundation
import Testing
@testable import JPYKit

struct AgentHooksTests {
    private let hooks = AgentHooks(tool: .claude, command: "/usr/bin/perl '/tmp/it'\\''s/hook.pl' claude 2>/dev/null || :", hearsInterrupts: true)

    private let settings = """
    {
      "zoom": 1.50,
      "model": "opus\\u00e9",
      "hooks": {
        "Stop": [
          { "hooks": [{ "type": "command", "command": "afplay done.aiff" }] }
        ],
        "PreToolUse": [{"matcher": "Bash", "hooks": []}]
      },
      "alpha": { "b": [1,2 , 3] }
    }

    """

    @Test func linesGoInAndOutWithoutTouchingTheRest() throws {
        let tabs = settings.replacingOccurrences(of: "  ", with: "\t")
        for text in [settings, tabs, "{\"a\": 1, \"hooks\": {\"Stop\": [{\"hooks\": []}]}}", "{\"b\": 2}", "{\n  \"b\": 2\n}\n", "{}"] {
            let old = Data(text.utf8)
            let new = try hooks.adding(to: old)
            #expect(try hooks.state(of: old) == .absent)
            #expect(try hooks.state(of: new) == .installed)
            #expect(try hooks.adding(to: new) == new)
            #expect(String(decoding: try #require(try hooks.removing(from: new)), as: UTF8.self) == text)
        }
    }

    @Test func existingHooksStayFirst() throws {
        let root = try #require(try JSONSerialization.jsonObject(with: hooks.adding(to: Data(settings.utf8))) as? [String: Any])
        let events = try #require(root["hooks"] as? [String: [[String: Any]]])
        #expect(events["Stop"]?.count == 2 && events["PreToolUse"]?.count == 1)
        #expect(((events["Stop"]?.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String) == "afplay done.aiff")
        #expect(Set(events.keys) == Set(hooks.entries.map(\.event) + ["PreToolUse"]))
    }

    @Test func aHandlerAddedToOurGroupSurvives() throws {
        let line = try #require(hooks.entries.first { $0.event == "Stop" }?.line)
        let shared = line.replacingOccurrences(of: "\"hooks\": [", with: "\"hooks\": [{ \"type\": \"command\", \"command\": \"mine\" }, ")
        let text = "{ \"hooks\": { \"Stop\": [\(shared)] } }"
        let left = String(decoding: try #require(try hooks.removing(from: Data(text.utf8))), as: UTF8.self)
        #expect(left.contains("mine") && !left.contains("perl"))
        #expect(try hooks.state(of: Data(text.utf8)) == .partial)
    }

    @Test func filesThatCannotBeReadSafelyAreRefused() {
        for text in ["", "// note\n{}", "{\"a\": 1", "[]", "{\"hooks\": []}", "{\"hooks\": {\"Stop\": {}}}",
                     "{\"hooks\": {}, \"hooks\": {}}", "{\"hooks\": {\"Stop\": null}}"] {
            #expect(throws: (any Error).self) { try hooks.adding(to: Data(text.utf8)) }
        }
    }

    @Test func toolsGetOnlyEventsTheyDocument() throws {
        let codex = AgentHooks(tool: .codex, command: "x", hearsInterrupts: false).entries
        #expect(!codex.contains { ["Notification", "StopFailure", "PostToolUseFailure"].contains($0.event) })
        #expect(codex.contains { $0.event == "Interrupt" })
        let old = AgentHooks(tool: .claude, command: "x", hearsInterrupts: false)
        #expect(!old.entries.contains { $0.event == "Interrupt" })
        #expect(try hooks.state(of: Data(hooks.text.utf8)) == .installed)
    }

    @Test func versionsAreCompared() {
        #expect(ClaudeVersion.isRecent("2.1.335 (Claude Code)") && ClaudeVersion.isRecent("3.0.0"))
        #expect(!ClaudeVersion.isRecent("2.1.334") && !ClaudeVersion.isRecent("1.9.900") && !ClaudeVersion.isRecent("oops"))
    }

    @Test func emptyPartsAndSpacingComeBackByteForByte() throws {
        let mine = #"{ "hooks": [{"type":"command","command":"mine"}] }"#
        for text in ["{ }", "{\n}\n", "{\"hooks\": {}}", "{\n  \"hooks\": {\n  }\n}", "{\"hooks\":{\"Stop\":[]}}", "{\"hooks\":{\"Stop\":[ ],\"PreToolUse\":[\(mine)]}}",
                     "{\"hooks\":{\"Stop\":[ \(mine) ]}}", "{\r\n  \"a\": 1\r\n}\r\n", "{\r\n  \"hooks\": {\r\n    \"Stop\": [\r\n      \(mine)\r\n    ]\r\n  }\r\n}",
                     "{\"a\":1 , \"b\":2 }", "{\"hooks\":{\"Stop\":[]},\"z\":1}"] {
            let new = try hooks.adding(to: Data(text.utf8))
            #expect(try hooks.state(of: new) == .installed)
            #expect(try hooks.removing(from: new) == Data(text.utf8), "\(text)")
        }
    }

    /// Settings of any shape, written by any tool.
    @Test func randomFilesComeBackByteForByte() throws {
        var random = SeededGenerator(state: 7)
        func space() -> String { ["", "", " ", "\n", "\n  ", "\r\n\t", "  "].randomElement(using: &random)! }
        func list(_ items: [String], _ open: String, _ close: String) -> String {
            open + (items.isEmpty ? space() : items.map { space() + $0 + space() }.joined(separator: ",")) + close
        }
        func value(_ depth: Int) -> String {
            switch Int.random(in: 0..<(depth > 2 ? 4 : 6), using: &random) {
            case 0: "\"t\\\"ex]t\\u00e9,{\""
            case 1: "-1.50e3"
            case 2: "null"
            case 3: "\"é\""
            case 4: list((0..<Int.random(in: 0...3, using: &random)).map { _ in value(depth + 1) }, "[", "]")
            default: list((0..<Int.random(in: 0...3, using: &random)).map { "\"k\($0)\"\(space()):\(space())\(value(depth + 1))" }, "{", "}")
            }
        }
        for _ in 0..<150 {
            let events = ["Stop", "PreToolUse", "SessionStart"].filter { _ in Bool.random(using: &random) }.map { event in
                let groups = (0..<Int.random(in: 0...2, using: &random)).map { "{\"matcher\":\"\($0)\",\"hooks\":\(space())[{\"type\":\"command\",\"command\":\"mine\"}]}" }
                return "\"\(event)\":\(space())\(list(groups, "[", "]"))"
            }
            var items = (0..<Int.random(in: 0...3, using: &random)).map { "\"o\($0)\":\(value(0))" }
            if Bool.random(using: &random) { items.insert("\"hooks\":\(space())\(list(events, "{", "}"))", at: Int.random(in: 0...items.count, using: &random)) }
            let text = list(items, "{", "}") + space(), new = try hooks.adding(to: Data(text.utf8))
            #expect(try hooks.state(of: new) == .installed)
            #expect(try hooks.removing(from: new) == Data(text.utf8), "\(text.debugDescription)")
        }
    }

    @Test func linesOfAnotherVersionOrHomeAreFoundAndReplaced() throws {
        // As the first version wrote them, for somebody whose home folder had another name.
        let old = #"{ "type": "command", "command": "/usr/bin/perl '/Users/sam'\\''s/Library/Application Support/jpy/agents/hook.pl' claude 2>/dev/null || :", "timeout": 70 }"#
        let text = "{\n  \"hooks\": {\n    \"PermissionRequest\": [\n      { \"hooks\": [\(old)] }\n    ]\n  },\n  \"a\": 1\n}\n"
        #expect(try hooks.state(of: Data(text.utf8)) == .partial)
        let new = try hooks.adding(to: Data(text.utf8))
        #expect(try hooks.state(of: new) == .installed)
        #expect(!String(decoding: new, as: UTF8.self).contains("/Users/sam"))
        #expect(try hooks.removing(from: new) == Data("{\n  \"a\": 1\n}\n".utf8))
    }

    @Test func everyLoginHasItsOwnFile() {
        let home = URL(fileURLWithPath: "/Users/sample"), helper = AgentHelper(folder: home.appending(path: "jpy/agents"))
        let accounts = [AgentAccount(tool: .claude), AgentAccount(tool: .claude, folder: "/Users/sample/.claude-work", name: "Work")]
        let files = helper.files(with: accounts, in: .local(home: home, environment: ["CODEX_HOME": "/Volumes/x/codex"]))
        #expect(files.map(\.url.path) == ["/Users/sample/.claude-work/settings.json", "/Users/sample/.claude/settings.json", "/Volumes/x/codex/hooks.json"])
    }

    @Test func aLineSomebodyChangedIsLeftButNoticed() throws {
        let changed = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say hi; /usr/bin/perl '/Users/a/Library/Application Support/jpy/agents/hook.pl' claude"}]}]}}"#
        #expect(try hooks.state(of: Data(changed.utf8)) == .absent && hooks.isMentioned(in: Data(changed.utf8)))
        #expect(try hooks.removing(from: Data(changed.utf8)) == Data(changed.utf8))
        #expect(try !hooks.isMentioned(in: Data(settings.utf8)))
    }

    /// Both tools ignore what a background hook says, and what any hook says at the end of a session or after an interrupt.
    @Test func noLineCanAllowOrDeny() {
        for tool in AgentTool.allCases {
            for entry in AgentHooks(tool: tool, command: "x", hearsInterrupts: true).entries {
                #expect(entry.line.contains(#""async": true"#) != ["SessionEnd", "Interrupt"].contains(entry.event))
            }
        }
    }

    @Test func aLargeFileIsHandledWithinReach() throws {
        let text = Data(("{\"a\": [" + Array(repeating: "\"xxxxxxxxxxxxxxxxxxxx\"", count: 20_000).joined(separator: ", ") + "]}").utf8)
        #expect(text.count < AgentHookFile.maximumSize)
        let start = ContinuousClock.now
        #expect(try hooks.removing(from: hooks.adding(to: text)) == text)
        #expect(ContinuousClock.now - start < .seconds(40))
    }

    // MARK: On disk

    private func inFolder(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-hooks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try work(folder)
    }

    private func names(_ folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    @Test func fileKeepsItsModeItsLinkAndLeavesNothingBehind() throws {
        try inFolder { folder in
            let real = folder.appending(path: "dotfile.json"), link = folder.appending(path: "settings.json")
            try Data(settings.utf8).write(to: real)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: real.path)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
            #expect(setxattr(real.path, "test.mark", "x", 1, 0, 0) == 0)
            let file = AgentHookFile(url: link, hooks: hooks)

            let copy = try #require(try file.add())
            #expect(try Data(contentsOf: copy) == Data(settings.utf8))
            #expect(try FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int == 0o600)
            #expect(try file.state() == .installed)
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path).hasSuffix("dotfile.json"))
            #expect(try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o644)
            #expect(getxattr(real.path, "test.mark", nil, 0, 0, 0) == 1)
            #expect(try file.remove(now: .now + 60) == nil)
            #expect(try Data(contentsOf: real) == Data(settings.utf8))
            #expect(try names(folder) == ["dotfile.json", "settings.json"])
        }
    }

    @Test func onlyTheLatestCopyStaysWhenMoreHasChanged() throws {
        try inFolder { folder in
            let file = AgentHookFile(url: folder.appending(path: "settings.json"), hooks: hooks)
            try Data(settings.utf8).write(to: file.url)
            try Data("mine".utf8).write(to: folder.appending(path: "settings.json.before-jpy-mine"))
            try file.add()
            let edited = String(decoding: try Data(contentsOf: file.url), as: UTF8.self).replacingOccurrences(of: "1.50", with: "2.5")
            try Data(edited.utf8).write(to: file.url)
            let copy = try #require(try file.remove(now: .now + 60))
            #expect(try Data(contentsOf: copy) == Data(edited.utf8))
            #expect(try Data(contentsOf: file.url) == Data(settings.replacingOccurrences(of: "1.50", with: "2.5").utf8))
            #expect(try names(folder) == ["settings.json", copy.lastPathComponent, "settings.json.before-jpy-mine"].sorted())
        }
    }

    @Test func aFileThatWasNotThereGoesAgain() throws {
        try inFolder { folder in
            let file = AgentHookFile(url: folder.appending(path: "hooks.json"), hooks: hooks)
            #expect(try file.add() == nil)
            #expect(try file.state() == .installed)
            try file.remove()
            #expect(try names(folder).isEmpty)
            try Data("{}".utf8).write(to: file.url)
            try file.add()
            try file.remove(now: .now + 60)
            #expect(try Data(contentsOf: file.url) == Data("{}".utf8))
        }
    }

    @Test func aChangeAtTheSameMomentIsNotLost() throws {
        try inFolder { folder in
            let file = AgentHookFile(url: folder.appending(path: "settings.json"), hooks: hooks), draft = folder.appending(path: "draft")
            let other = Data("{\"theirs\": 1}".utf8)
            try other.write(to: file.url)
            #expect(throws: AgentHookFile.Problem.changed) { try file.replace(Data("{}".utf8), with: Data("jpy".utf8)) }
            #expect(throws: AgentHookFile.Problem.changed) { try file.replace(nil, with: Data("jpy".utf8)) }
            #expect(throws: AgentHookFile.Problem.changed) { try file.takeAway(file.url, to: draft, expecting: Data("{}".utf8)) }
            #expect(try Data(contentsOf: file.url) == other)
            // The other program saves after the last look.
            try Data("jpy".utf8).write(to: draft)
            #expect(throws: AgentHookFile.Problem.changed) { try file.exchange(draft, file.url, expecting: Data("{}".utf8)) }
            #expect(try Data(contentsOf: file.url) == other)
        }
    }

    @Test func missingAndBrokenFilesAreLeftAlone() throws {
        try inFolder { folder in
            #expect(throws: AgentHookFile.Problem.noTool) { try AgentHookFile(url: folder.appending(path: "none/hooks.json"), hooks: hooks).add() }
            let file = AgentHookFile(url: folder.appending(path: "hooks.json"), hooks: hooks)
            #expect(try file.state() == .absent)
            for broken in [Data("{ broken".utf8), Data(("{\"a\": \"" + String(repeating: "x", count: AgentHookFile.maximumSize) + "\"}").utf8)] {
                try broken.write(to: file.url)
                #expect(throws: AgentHookFile.Problem.unreadable) { try file.add() }
                #expect(try Data(contentsOf: file.url) == broken)
            }
            #expect(try names(folder) == ["hooks.json"])
        }
    }

    /// Swapping such a file would unlock it, or cut it off from its other name.
    @Test func lockedAndSharedFilesAreLeftAlone() throws {
        try inFolder { folder in
            let file = AgentHookFile(url: folder.appending(path: "settings.json"), hooks: hooks), other = folder.appending(path: "dotfile.json")
            try Data(settings.utf8).write(to: file.url)
            for (mode, isShared) in [(0o444, false), (0o600, true)] {
                #expect(chmod(file.url.path, mode_t(mode)) == 0)
                if isShared { try FileManager.default.linkItem(at: file.url, to: other) }
                #expect(throws: AgentHookFile.Problem.locked) { try file.add() }
                #expect(try file.state() == .absent && Data(contentsOf: file.url) == Data(settings.utf8))
                #expect(try names(folder) == (isShared ? ["dotfile.json", "settings.json"] : ["settings.json"]))
            }
        }
    }

    /// The tools and other installers write the whole file again, in their own style and with their own hooks behind jpy's.
    @Test func linesStillComeOutAfterAnotherProgramRewroteTheFile() throws {
        func object(_ data: Data) throws -> NSMutableDictionary {
            try #require(try JSONSerialization.jsonObject(with: data, options: .mutableContainers) as? NSMutableDictionary)
        }
        for style: JSONSerialization.WritingOptions in [[], [.prettyPrinted, .sortedKeys]] {
            func theirs(_ root: NSMutableDictionary) throws -> NSMutableDictionary {
                let events = try #require(root["hooks"] as? NSMutableDictionary)
                let list = events["SessionStart"] as? NSMutableArray ?? []
                list.add(["hooks": [["type": "command", "command": "theirs"]]])
                events["SessionStart"] = list
                return root
            }
            let written = try JSONSerialization.data(withJSONObject: theirs(object(hooks.adding(to: Data(settings.utf8)))), options: style)
            #expect(try hooks.state(of: written) == .installed)
            let left = try object(#require(try hooks.removing(from: written)))
            let events = try #require(left["hooks"] as? NSMutableDictionary)
            for (name, list) in events where (list as? NSArray)?.count == 0 { events.removeObject(forKey: name) }
            #expect(try left == theirs(object(Data(settings.utf8))))
        }
    }

    @Test func theScriptGoesOnceNothingCallsIt() throws {
        try inFolder { folder in
            let helper = AgentHelper(folder: folder.appending(path: "agents")), tool = folder.appending(path: "tool")
            try FileManager.default.createDirectory(at: tool, withIntermediateDirectories: true)
            let own = AgentHooks(tool: .claude, command: helper.command(for: .claude), hearsInterrupts: true)
            let file = AgentHookFile(url: tool.appending(path: "settings.json"), hooks: own)
            let missing = AgentHookFile(url: folder.appending(path: "none/hooks.json"), hooks: own)
            func isThere() -> Bool { FileManager.default.fileExists(atPath: helper.folder.path) }
            try helper.install()
            try file.add()
            helper.removeIfUnused(by: [file, missing])
            #expect(isThere())
            try Data("{ broken".utf8).write(to: file.url)
            helper.removeIfUnused(by: [file, missing])
            #expect(isThere())
            try FileManager.default.removeItem(at: file.url)
            helper.removeIfUnused(by: [file, missing])
            #expect(!isThere())
        }
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
