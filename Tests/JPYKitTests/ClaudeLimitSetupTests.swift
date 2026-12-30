import Foundation
import Testing
@testable import JPYKit

/// Every test runs the real script, in a home folder of its own.
@Suite struct ClaudeLimitSetupTests {
    private static let input = #"{"model":{"display_name":"Sample"},"rate_limits":{"five_hour":{"used_percentage":40,"resets_at":1767790000},"seven_day":{"used_percentage":12.5,"resets_at":1768000000}},"note":"a \"b\" $HOME `x` \\n"}"#
    private static let limits = AgentLimits(fiveHour: AgentLimit(usedPercent: 40, resetEpoch: 1_767_790_000),
                                            weekly: AgentLimit(usedPercent: 12.5, resetEpoch: 1_768_000_000))

    @Test(arguments: [
        #"input=$(cat); printf '%s' "$input" | /usr/bin/perl -MJSON::PP -0777 -ne 'print decode_json($_)->{model}{display_name}, "\n"'"#,
        #"cat"#,
        #"~/.claude/statusline.sh --theme "dark blue" 'it'\''s'"#,
        "printf '\\033[31mred\\033[0m é 日本\\n'\nprintf 'second line'",
        "echo out; echo problem >&2; exit 3",
        "while read -r line; do echo \"got $line\"; done",
    ]) func anExistingStatusLineGoesOnAsBefore(command: String) async throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.write("#!/bin/sh\necho \"$# $2 $3\"; wc -c\n", to: ".claude/statusline.sh", mode: 0o755)
        let settings = """
        {
          "model": "opus",
          "permissions": { "allow": ["Bash(ls:*)"], "10": 1, "deny": [] },
          "statusLine": {
            "type": "command",
            "command": \(try quoted(command)),
            "padding": 2
          },
          "env": {}
        }

        """
        try home.write(settings, to: home.settings, mode: 0o640)
        let before = try home.sh(command, input: Self.input)

        #expect(try home.setUp().status == 0)
        let line = try home.statusLine()
        #expect(line["padding"] as? Int == 2 && line["type"] as? String == "command")
        #expect(try home.sh(#require(line["command"] as? String), input: Self.input) == before)
        try await home.waitForLimits(Self.limits)
        #expect(try home.keys() == ["model", "permissions", "statusLine", "env"])
        #expect(try home.mode(home.settings) == 0o640)

        // A second time changes nothing and does not wrap itself.
        let once = try home.text(home.settings)
        #expect(try home.setUp().status == 0)
        #expect(try home.text(home.settings) == once)
        #expect(try home.sh(#require(line["command"] as? String), input: Self.input) == before)

        #expect(try home.setUp("undo").status == 0)
        let after = try home.statusLine()
        #expect(after["command"] as? String == command && after["padding"] as? Int == 2 && after.count == 3)
        #expect(try home.files() == ["settings.json", "statusline.sh"])
    }

    @Test func undoGivesBackTheSameBytes() throws {
        for (indent, end) in [("  ", "\n"), ("\t", ""), ("    ", "\n")] {
            let home = try FakeHome()
            defer { home.remove() }
            let text = "{\n\(indent)\"theme\": \"dark/é\",\n\(indent)\"statusLine\": {\n\(indent)\(indent)\"type\": \"command\",\n\(indent)\(indent)\"command\": \"date\"\n\(indent)}\n}" + end
            try home.write(text, to: home.settings)
            #expect(try home.setUp().status == 0)
            #expect(try home.text(home.settings) != text)
            #expect(try home.setUp("undo").status == 0)
            #expect(try home.text(home.settings) == text)
        }
    }

    @Test func worksWithoutAStatusLineOrSettings() async throws {
        for text in [nil, "", "{}\n", #"{"theme":"dark"}"#] {
            let home = try FakeHome()
            defer { home.remove() }
            if let text { try home.write(text, to: home.settings) }
            #expect(try home.setUp().status == 0)
            let run = try home.sh(#require(home.statusLine()["command"] as? String), input: Self.input)
            #expect(run == Run(status: 0, output: "", problem: ""))
            try await home.waitForLimits(Self.limits)
            #expect(try home.setUp("undo").status == 0)
            #expect(try home.files() == (text == nil ? [] : ["settings.json"]))
            if text != nil { #expect(try home.keys() == (text?.contains("theme") == true ? ["theme"] : [])) }
        }
    }

    @Test func leavesWhatItCannotReadAlone() throws {
        for text in ["{ // mine\n \"a\": 1 }", "[1]", "{\"statusLine\": ", "null"] {
            let home = try FakeHome()
            defer { home.remove() }
            try home.write(text, to: home.settings)
            for mode in [nil, "undo"] {
                let run = try home.setUp(mode)
                #expect(run.status == 1 && run.problem.contains("nothing was changed"))
            }
            #expect(try home.text(home.settings) == text)
            #expect(try home.files() == ["settings.json"])
        }
        let home = try FakeHome()
        defer { home.remove() }
        #expect(try home.setUp("sideways").status == 1)
        #expect(try home.setUp("undo").output == "Nothing to undo.\n")
        #expect(try home.files() == [])
        try FileManager.default.removeItem(at: home.url.appending(path: ".claude"))
        #expect(try home.setUp().problem.contains("Start Claude Code once"))
    }

    @Test func aStatusLineChangedLaterIsKept() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.write(#"{"statusLine":{"type":"command","command":"date"}}"#, to: home.settings)
        #expect(try home.setUp().status == 0)
        let mine = #"{"statusLine":{"type":"command","command":"uptime"},"new":true}"#
        try home.write(mine, to: home.settings)
        #expect(try home.setUp("undo").output.contains("left alone"))
        #expect(try home.text(home.settings) == mine)
        // Setting it up again starts from the new one.
        #expect(try home.setUp().status == 0)
        #expect(try home.setUp("undo").status == 0)
        #expect(try home.statusLine()["command"] as? String == "uptime")

        #expect(try home.setUp().status == 0)
        try home.write("broken", to: ".claude/jpy-statusline-before.json")
        let installed = try home.text(home.settings)
        #expect(try home.setUp("undo").status == 1)
        #expect(try home.text(home.settings) == installed)
    }

    @Test func linkedSettingsAndOddFoldersWork() throws {
        let home = try FakeHome(name: "it's a \"home\" $x")
        defer { home.remove() }
        try home.write(#"{"statusLine":{"type":"command","command":"echo mine"}}"#, to: "dotfiles/claude.json", mode: 0o600)
        let link = home.url.appending(path: home.settings)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../dotfiles/claude.json")
        #expect(try home.setUp().status == 0)
        #expect(try home.sh(#require(home.statusLine()["command"] as? String), input: Self.input).output == "mine\n")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "../dotfiles/claude.json")
        #expect(try home.setUp("undo").status == 0)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "../dotfiles/claude.json")
        #expect(try home.statusLine()["command"] as? String == "echo mine")
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.url.appending(path: "dotfiles").path) == ["claude.json"])
    }

    @Test func badInputNeverReplacesAReading() async throws {
        let home = try FakeHome()
        defer { home.remove() }
        #expect(try home.setUp().status == 0)
        let command = try #require(home.statusLine()["command"] as? String)
        _ = try home.sh(command, input: Self.input)
        try await home.waitForLimits(Self.limits)
        for input in ["", "text", "{}", #"{"rate_limits":null}"#] { #expect(try home.sh(command, input: input).status == 0) }
        try await home.waitForNoDrafts()
        try await home.waitForLimits(Self.limits)
        // Without jpy's folder, as after deleting the app, the status line still works.
        try FileManager.default.removeItem(at: home.support)
        #expect(try home.sh(command, input: Self.input).status == 0)
        #expect(!FileManager.default.fileExists(atPath: home.support.path))
    }

    /// macOS lets people choose what /bin/sh is.
    @Test(arguments: ["/bin/dash", "/bin/zsh --emulate sh", "/bin/bash --posix"]) func everyShellWillDo(shell: String) async throws {
        let home = try FakeHome(name: "it's a \"home\" $x")
        defer { home.remove() }
        let text = "{\n  \"statusLine\": {\n    \"type\": \"command\",\n    \"command\": \"printf '%s' 'a\\\\tb'; cat\"\n  }\n}\n"
        try home.write(text, to: home.settings)
        let expected = try home.sh(#require(home.statusLine()["command"] as? String), input: Self.input)
        for _ in 0..<2 { #expect(try home.setUp(shell: shell) == Run(status: 0, output: "Done. The limits appear in jpy after the next answer from Claude Code.\n", problem: "")) }
        let command = try #require(home.statusLine()["command"] as? String).replacingOccurrences(of: "/bin/sh ", with: shell + " ")
        #expect(try home.sh(command, input: Self.input) == expected)
        try await home.waitForLimits(Self.limits)
        #expect(try home.setUp("undo", shell: shell).status == 0)
        #expect(try home.text(home.settings) == text)
        #expect(try home.files() == ["settings.json"])
    }

    @Test func settingsThatCannotBeWrittenStayAndNothingIsLeftBehind() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let text = #"{"statusLine":{"type":"command","command":"date"}}"#
        try home.write(text, to: home.settings, mode: 0o444)
        let run = try home.setUp()
        #expect(run.status == 1 && run.problem.hasSuffix("Nothing was changed.\n") && run.problem.contains("settings.json"))
        #expect(try home.text(home.settings) == text)
        #expect(try home.files() == ["settings.json"])
    }

    /// A new Mac or a new account name: everything came along, but the line still points to the old folder.
    @Test func aMovedHomeIsRepaired() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.write(#"{"statusLine":{"type":"command","command":"echo mine"}}"#, to: home.settings)
        #expect(try home.setUp().status == 0)
        let moved = try home.text(home.settings).replacingOccurrences(of: home.url.path, with: "/Users/somebody else's".replacingOccurrences(of: "'", with: #"'\\''"#))
        for mode in [nil, "undo"] {
            try home.write(moved, to: home.settings)
            #expect(try home.setUp(mode).status == 0)
            #expect(try home.sh(#require(home.statusLine()["command"] as? String), input: Self.input).output == "mine\n")
        }
        #expect(try home.files() == ["settings.json"])
    }

    @Test func knowsWhetherItIsStillInUse() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let paths = AgentPaths.local(home: home.url, environment: [:])
        #expect(!ClaudeLimitSetup.isInUse(by: AgentsOptions(), paths: paths))
        #expect(try home.setUp().status == 0)
        #expect(ClaudeLimitSetup.isInUse(by: AgentsOptions(), paths: paths))
        // Also when the script runs in one folder and jpy shows another.
        #expect(ClaudeLimitSetup.isInUse(by: AgentsOptions(accounts: [AgentAccount(tool: .claude, folder: "/nowhere")]), paths: paths))
    }

    /// Two logins would otherwise take turns in one file.
    @Test func eachAccountKeepsItsOwnLimits() async throws {
        let home = try FakeHome()
        defer { home.remove() }
        let work = home.url.appending(path: "it's work")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let script = try ClaudeLimitSetup.write(to: home.support)
        let command = try #require(ClaudeLimitSetup.command(for: script, account: work.path, home: home.url.path))
        #expect(try home.sh(command, input: "").status == 0 && home.setUp().status == 0)

        let settings = try JSONSerialization.jsonObject(with: Data(contentsOf: work.appending(path: "settings.json"))) as? [String: Any]
        let line = try #require((settings?["statusLine"] as? [String: Any])?["command"] as? String)
        _ = try home.sh(line, input: Self.input)
        let paths = AgentPaths.local(home: home.url, environment: [:]), source = AgentSource(tool: .claude, folder: work.path)
        let file = work.appending(path: ClaudeLimitSetup.limitsName)
        try await eventually("saved in its own folder") { (try? AgentLogParser().claudeLimits(Data(contentsOf: file))) == Self.limits }
        #expect(paths.claudeLimits(of: source, isOnly: false).path == file.path)
        #expect(!FileManager.default.fileExists(atPath: paths.claudeLimits.path), "The other account knows nothing yet.")

        #expect(try home.sh(command + ClaudeLimitSetup.undo, input: "").status == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: work.path).isEmpty)
        // One moved folder that was set up before has its limits in the shared file.
        #expect(paths.claudeLimits(of: source, isOnly: true).path == paths.claudeLimits.path)
        #expect(ClaudeLimitSetup.command(for: script, account: "/a\nb") == nil)
    }

    @Test func theCopiedCommandIsShort() {
        let command = ClaudeLimitSetup.command(for: URL(fileURLWithPath: "/Users/sample/Library/Application Support/jpy/claude-limits-setup.sh"), home: "/Users/sample")
        #expect(command == #"/bin/sh "$HOME/Library/Application Support/jpy/claude-limits-setup.sh""#)
    }

    private func quoted(_ text: String) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes]), as: UTF8.self)
    }
}

private struct Run: Equatable {
    var status: Int32
    var output: String
    var problem: String
}

private struct FakeHome {
    let url: URL
    let support: URL
    let settings = ".claude/settings.json"

    init(name: String = "home") throws {
        url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString).appending(path: name)
        support = url.appending(path: "Library/Application Support/jpy")
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: url.appending(path: ".claude"), withIntermediateDirectories: true)
    }

    /// As copied: written by jpy into its own folder and run by a shell.
    func setUp(_ mode: String? = nil, shell: String = "/bin/sh") throws -> Run {
        let command = ClaudeLimitSetup.command(for: try ClaudeLimitSetup.write(to: support), home: url.path)!.replacingOccurrences(of: "/bin/sh ", with: shell + " ")
        return try sh(command + (mode.map { " \($0)" } ?? ""), input: "")
    }

    func sh(_ command: String, input: String) throws -> Run {
        let process = Process(), pipes = [Pipe(), Pipe(), Pipe()]
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["HOME": url.path, "PATH": "/usr/bin:/bin"]
        process.currentDirectoryURL = url
        (process.standardInput, process.standardOutput, process.standardError) = (pipes[0], pipes[1], pipes[2])
        // A command that ignores its input closes the pipe early.
        signal(SIGPIPE, SIG_IGN)
        try process.run()
        try? pipes[0].fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try? pipes[0].fileHandleForWriting.close()
        let output = try pipes[1].fileHandleForReading.readToEnd() ?? Data(), problem = try pipes[2].fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        return Run(status: process.terminationStatus, output: String(decoding: output, as: UTF8.self), problem: String(decoding: problem, as: UTF8.self))
    }

    func write(_ text: String, to path: String, mode: Int = 0o644) throws {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
    }

    func text(_ path: String) throws -> String { String(decoding: try Data(contentsOf: url.appending(path: path)), as: UTF8.self) }
    func mode(_ path: String) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.appending(path: path).path)[.posixPermissions] as? Int
    }
    func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: url.appending(path: ".claude").path).sorted() }

    private func object() throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(text(settings).utf8)) as? [String: Any])
    }
    func statusLine() throws -> [String: Any] { try #require(object()["statusLine"] as? [String: Any]) }

    /// In the order they are written.
    func keys() throws -> [String] {
        let text = try text(settings)
        return try object().keys.sorted { text.range(of: "\"\($0)\"")!.lowerBound < text.range(of: "\"\($1)\"")!.lowerBound }
    }

    func waitForLimits(_ limits: AgentLimits) async throws {
        let file = support.appending(path: "claude-limits.json")
        try await eventually("the limits are saved") { (try? AgentLogParser().claudeLimits(Data(contentsOf: file))) == limits }
    }

    func waitForNoDrafts() async throws {
        try await eventually("no draft is left") { !((try? FileManager.default.contentsOfDirectory(atPath: support.path)) ?? []).contains { $0.hasPrefix(".claude") } }
    }

    func remove() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}
