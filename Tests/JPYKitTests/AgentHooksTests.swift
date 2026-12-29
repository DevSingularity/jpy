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
            #expect(String(decoding: try hooks.removing(from: new), as: UTF8.self) == text)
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
        let left = String(decoding: try hooks.removing(from: Data(text.utf8)), as: UTF8.self)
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
        for entry in codex + hooks.entries { #expect(entry.line.contains("async") == !["PermissionRequest", "SessionEnd", "Interrupt"].contains(entry.event) || entry.event == "Interrupt") }
        #expect(try hooks.state(of: Data(hooks.text.utf8)) == .installed)
    }

    @Test func versionsAreCompared() {
        #expect(ClaudeVersion.isRecent("2.1.335 (Claude Code)") && ClaudeVersion.isRecent("3.0.0"))
        #expect(!ClaudeVersion.isRecent("2.1.334") && !ClaudeVersion.isRecent("1.9.900") && !ClaudeVersion.isRecent("oops"))
    }

    @Test func fileKeepsItsModeItsLinkAndABackup() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-hooks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let real = folder.appending(path: "dotfile.json"), link = folder.appending(path: "settings.json")
        try Data(settings.utf8).write(to: real)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real.path)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let file = AgentHookFile(url: link, hooks: hooks)

        let backup = try #require(try file.add())
        #expect(try Data(contentsOf: backup) == Data(settings.utf8))
        #expect(try file.state() == .installed)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path).hasSuffix("dotfile.json"))
        #expect(try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o640)
        try file.remove(now: .now + 60)
        #expect(try Data(contentsOf: real) == Data(settings.utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".jpy") }.isEmpty)
    }

    @Test func missingAndBrokenFilesAreLeftAlone() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-hooks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = AgentHookFile(url: folder.appending(path: "hooks.json"), hooks: hooks)
        #expect(throws: AgentHookFile.Problem.noTool) { try file.add() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(try file.state() == .absent)
        #expect(try file.add() == nil)
        #expect(try file.state() == .installed)
        try Data("{ broken".utf8).write(to: file.url)
        #expect(throws: AgentHookFile.Problem.unreadable) { try file.add() }
        #expect(try Data(contentsOf: file.url) == Data("{ broken".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["hooks.json"])
    }
}
