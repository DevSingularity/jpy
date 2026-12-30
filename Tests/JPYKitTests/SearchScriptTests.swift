import AppKit
import SwiftUI
import Testing
@testable import JPYKit

@MainActor
@Suite struct SearchScriptTests {
    private let bench = QuickBench()
    private var model: QuickModel { bench.model }

    private func header(_ title: String, mode: String = "compact", _ more: String...) -> String {
        "#!/bin/bash\n\n# Required parameters:\n# @raycast.schemaVersion 1\n# @raycast.title \(title)\n# @raycast.mode \(mode)\n" + more.map { "# @raycast.\($0)\n" }.joined()
    }

    /// Real files in a folder of their own.
    private func add(_ files: [String: String]) async throws {
        let folder = bench.folder.appending(path: "It's scripts")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in files { try text.write(to: folder.appending(path: name), atomically: true, encoding: .utf8) }
        model.options.scriptFolders = [folder.path]
        try await eventually("the scripts") { !model.scripts.isEmpty }
    }

    // MARK: The header

    @Test func readsTheHeaderInAnyLanguage() throws {
        let python = try #require(SearchScript(path: "/a/b.py", text: "#!/usr/bin/env python3\n# @raycast.schemaVersion 1\n# @raycast.title Say hello\n# @raycast.mode fullOutput\n# @raycast.icon 🤖\n# @raycast.packageName Demo\n# @raycast.needsConfirmation true"))
        #expect(python.title == "Say hello" && python.mode == .full && python.emoji == "🤖" && python.package == "Demo" && python.needsConfirmation && python.folder == "/a")
        #expect(python.line() == "cd '/a' && /usr/bin/env python3 '/a/b.py'")
        let node = try #require(SearchScript(path: "/a/b.js", text: "#!/usr/bin/env node\n// @raycast.schemaVersion 1\n// @raycast.title Node\n// @raycast.mode silent\n// @raycast.icon https://example.com/a.png\n// @raycast.currentDirectoryPath ../work"))
        #expect(node.mode == .silent && node.emoji == nil && node.folder == "/work")
        #expect(SearchScript(path: "/a/b.sh", text: "#!/bin/bash\necho hello") == nil, "Without a header it is just a file")
        #expect(SearchScript(path: "/a/b.sh", text: "# @raycast.schemaVersion 2\n# @raycast.title Later") == nil)
    }

    @Test func readsArguments() throws {
        let script = try #require(SearchScript(path: "/a/b.sh", text: header("Flights", #"argument1 { "type": "text", "placeholder": "from city", "percentEncoded": true }"#,
            #"argument2 { "type": "dropdown", "placeholder": "Class", "data": [{"title": "First", "value": "1"}, {"title": "Second", "value": "2"}] }"#, #"argument3 { "type": "password", "placeholder": "Code", "optional": true }"#)))
        #expect(script.arguments.map(\.blank.title) == ["from city", "Class", "Code"] && script.arguments[1].blank.choices == ["First", "Second"])
        #expect(script.arguments[2].blank.isSecret && script.arguments[2].blank.usual == "" && script.arguments[0].blank.usual == nil)
        #expect(script.line(["argument1": "New York", "argument2": "Second"]).hasSuffix("'/a/b.sh' 'New%20York' '2' ''"))
        #expect(script.line(["argument3": "'; rm -rf ~ #"]).hasSuffix(#"''\''; rm -rf ~ #'"#), "What is typed can never become a command")
    }

    // MARK: Running

    @Test func nothingIsReadUntilAFolderIsAdded() {
        model.opened()
        model.query = "script"
        #expect(model.scripts.isEmpty && QuickOptions().scriptFolders.isEmpty)
    }

    @Test func runsOneAndSaysItsLastLine() async throws {
        try await add(["greet.sh": header("Greet", #"argument1 { "type": "text", "placeholder": "Name" }"#) + "echo first\necho \"Hello $1 from $(basename \"$PWD\")\"", "x.template.sh": header("Never"), "notes.txt": "nothing"])
        #expect(model.scripts.map(\.title) == ["Greet"])
        model.opened()
        bench.enter("greet")
        #expect(model.filling?.blank.title == "Name")
        bench.enter(#"Maya "$HOME" `id`"#)
        #expect(model.result == "Running" && model.isRunningScript && bench.dismissals == 0)
        try await eventually("the answer") { model.result != "Running" }
        #expect(model.result == #"Hello Maya "$HOME" `id` from It's scripts"# && !model.isRunningScript)
    }

    @Test func aSilentOneClosesAndSpeaksInTheNotch() async throws {
        var said: [String] = []
        model.say = { said.append($0) }
        try await add(["a.sh": header("Works", mode: "silent") + "echo fine", "b.sh": header("Breaks", mode: "silent") + "echo sorry >&2; exit 3", "c.sh": header("Quiet", mode: "silent") + "true"])
        model.opened()
        for (index, title) in ["Works", "Breaks", "Quiet"].enumerated() {
            bench.enter(title)
            #expect(bench.dismissals == index + 1)
            try await eventually("said") { said.count == index + 1 }
        }
        #expect(said == ["fine", "Breaks: sorry", "Done"])
    }

    @Test func fullOutputStaysUntilEscape() async throws {
        try await add(["a.sh": header("Report", mode: "fullOutput") + "for i in $(seq 1 30); do echo line $i; done"])
        model.opened()
        bench.enter("report")
        guard case .output = model.pane else { Issue.record("Shows the output"); return }
        try await eventually("the output") { model.output != nil }
        #expect(model.output?.text.hasSuffix("line 30") == true)
        model.scrollOutput(from: 0, by: 999)
        guard case .output(_, 29) = model.pane else { Issue.record("Stops at the last line"); return }
        model.copyOutput(bench.paster)
        #expect(bench.copied.first?.hasPrefix("line 1\n") == true)
        #expect(model.escape() && model.pane == .preview && model.output == nil && model.query == "report")
    }

    @Test func asksBeforeOneThatWantsIt() async throws {
        try await add(["a.sh": header("Wipe", "needsConfirmation true") + "echo gone"])
        model.confirmDelay = .zero
        model.opened()
        bench.enter("wipe")
        #expect(model.question == "Run Wipe?" && !model.isRunningScript)
        bench.press()
        try await eventually("ran") { model.result == "gone" }
    }

    @Test func escapeStopsIt() async throws {
        let mark = bench.folder.appending(path: "late")
        try await add(["a.sh": header("Slow") + "sleep 2; touch '\(mark.path)'"])
        model.opened()
        bench.enter("slow")
        #expect(model.isRunningScript)
        #expect(model.escape() && !model.isRunningScript && model.query == "slow")
        try await Task.sleep(for: .seconds(2.5))
        #expect(!FileManager.default.fileExists(atPath: mark.path))
    }

    @Test func aShortcutRunsItBeforeSearchWasEverOpen() async throws {
        var said: [String] = []
        try await add(["a.sh": header("Hi") + "echo hi"])
        let id = try #require(model.scripts.first.map { "script:\($0.path)" })
        bench.preferences.values.searchHandles = [QuickHandle(id: id, name: "Hi", shortcut: HotKey(keyCode: 4, modifiers: [.control, .option]))]
        let other = QuickModel(preferences: bench.preferences, folder: bench.folder.appending(path: "other"), finder: StubFiles())
        other.say = { said.append($0) }
        #expect(other.runShortcut(id, paster: bench.paster) == .done)
        try await eventually("said") { said == ["hi"] }
    }

    @Test func aPasswordShowsDots() {
        for isSecret in [true, false] {
            let view = NSHostingView(rootView: QuickSearchField(text: .constant("secret"), placeholder: "Code", isSecret: isSecret) { _ in }.frame(width: 200, height: 40))
            TestWindows.refusesOtherProcesses
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            func field(_ view: NSView) -> NSTextField? { view as? NSTextField ?? view.subviews.lazy.compactMap(field).first }
            #expect((field(view) is NSSecureTextField) == isSecret && field(view)?.stringValue == "secret" && field(view)?.isEditable == true)
            window.contentView = nil
        }
    }
}
