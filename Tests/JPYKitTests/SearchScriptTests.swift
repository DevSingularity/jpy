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
        let example = "# @raycast.schemaVersion 1\n# @raycast.title Example\nDelete everything"
        #expect(SearchScript(path: "/a/README.md", text: example) == nil && SearchScript(path: "/a/b.txt", text: example) == nil, "Text that only shows a header is not a script")
        #expect(SearchScript(path: "/a/b.sh", text: example)?.title == "Example")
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
        model.say = { said.append("\($0) \($1)") }
        try await add(["a.sh": header("Works", mode: "silent") + "echo fine", "b.sh": header("Breaks", mode: "silent") + "echo sorry >&2; exit 3", "c.sh": header("Quiet", mode: "silent") + "true"])
        model.opened()
        for (index, title) in ["Works", "Breaks", "Quiet"].enumerated() {
            bench.enter(title)
            #expect(bench.dismissals == index + 1)
            try await eventually("said") { said.count == index + 1 }
        }
        #expect(said == ["Works: fine true", "Breaks: sorry false", "Quiet: Done true"])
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
        other.options.scriptFolders = model.options.scriptFolders
        other.say = { text, _ in said.append(text) }
        #expect(other.runShortcut(id, paster: bench.paster) == .done)
        try await eventually("said") { said == ["Hi: hi"] }
    }

    // MARK: Nothing runs that was not chosen

    private func count(_ mark: URL) -> Int { ((try? String(contentsOf: mark, encoding: .utf8)) ?? "").count }

    @Test func oneThatChangedSinceIsShownAgainFirst() async throws {
        let mark = bench.folder.appending(path: "ran")
        try await add(["a.sh": header("Clean") + "true"])
        let path = try #require(model.scripts.first?.path)
        model.confirmDelay = .zero
        model.opened()
        model.query = "clean"
        try (header("Clean", "needsConfirmation true") + "printf x > '\(mark.path)'").write(toFile: path, atomically: true, encoding: .utf8)
        bench.press()
        #expect(model.failure == "Clean has changed. Press Return again.")
        bench.press()
        #expect(model.question == "Run Clean?" && !model.isRunningScript && count(mark) == 0)
        bench.press()
        try await eventually("ran") { count(mark) == 1 && !model.isRunningScript }
        try FileManager.default.removeItem(atPath: path)
        bench.press()
        #expect(model.failure == "Clean is no longer there.")
    }

    @Test func aShortcutReadsItAgainAndOnlyFromAFolderThatIsStillAdded() async throws {
        let mark = bench.folder.appending(path: "ran")
        try await add(["a.sh": header("Clean", mode: "silent") + "true"])
        let path = try #require(model.scripts.first?.path), id = "script:\(path)"
        bench.preferences.values.searchHandles = [QuickHandle(id: id, name: "Clean", shortcut: HotKey(keyCode: 4, modifiers: [.control, .option]))]
        try (header("Clean", mode: "silent", "needsConfirmation true") + "printf x > '\(mark.path)'").write(toFile: path, atomically: true, encoding: .utf8)
        #expect(model.runShortcut(id, paster: bench.paster) == .asks)
        model.opened()
        #expect(model.question == "Run Clean?")
        model.options.scriptFolders = []
        #expect(model.runShortcut(id, paster: bench.paster) == .asks)
        model.opened()
        #expect(model.failure == "Clean is no longer there." && model.question == nil)
        try await Task.sleep(for: .milliseconds(300))
        #expect(count(mark) == 0)
    }

    @Test func aQuestionComesBeforeTheBlanksAndIsNotLost() async throws {
        try await add(["a.sh": header("Wipe", "needsConfirmation true", #"argument1 { "type": "text", "placeholder": "Disk" }"#) + "echo gone $1"])
        let id = try #require(model.scripts.first.map { "script:\($0.path)" })
        bench.preferences.values.searchHandles = [QuickHandle(id: id, name: "Wipe", shortcut: HotKey(keyCode: 4, modifiers: [.control, .option]))]
        model.confirmDelay = .zero
        #expect(model.runShortcut(id, paster: bench.paster) == .asks)
        model.opened()
        #expect(model.question == "Run Wipe?" && model.filling == nil)
        bench.press()
        #expect(model.filling?.blank.title == "Disk")
        bench.enter("two")
        try await eventually("ran") { model.result == "gone two" }
    }

    @Test func twoScriptsWithOneNameAreNotMixedUp() async throws {
        try await add(["a.sh": header("Deploy") + "echo first", "b.sh": header("Deploy", "needsConfirmation true") + "echo second"])
        let second = try #require(model.scripts.first { $0.path.hasSuffix("b.sh") }), id = "script:\(second.path)"
        bench.preferences.values.searchHandles = [QuickHandle(id: id, name: "Deploy", shortcut: HotKey(keyCode: 4, modifiers: [.control, .option]))]
        model.confirmDelay = .zero
        for isHidden in [false, true] {
            if isHidden { model.options.hidden = [.scripts] }
            #expect(model.runShortcut(id, paster: bench.paster) == .asks)
            model.opened()
            #expect(model.selected?.id == id && model.question == "Run Deploy?", "hidden: \(isHidden)")
        }
        bench.press()
        try await eventually("ran") { model.result == "second" }
    }

    @Test func twoReturnsRunItOnce() async throws {
        let mark = bench.folder.appending(path: "ran")
        try await add(["a.sh": header("Add") + "printf x >> '\(mark.path)'; sleep 1"])
        model.confirmDelay = .zero
        model.opened()
        bench.enter("add")
        bench.press()
        bench.press()
        #expect(model.result == "Running")
        try await eventually("ended") { !model.isRunningScript }
        #expect(count(mark) == 1)
    }

    // MARK: While one runs

    @Test func anEarlierOneNeverSpeaksForALaterOne() async throws {
        var said: [String] = []
        let go = bench.folder.appending(path: "go")
        model.say = { text, _ in said.append(text) }
        try await add(["a.sh": header("Early") + "while [ ! -e '\(go.path)' ]; do sleep 0.05; done; echo early", "b.sh": header("Late", mode: "fullOutput") + "sleep 60"])
        model.opened()
        bench.enter("early")
        bench.enter("late")
        #expect(model.isRunningScript)
        try Data().write(to: go)
        try await eventually("said") { said == ["Early: early"] }
        #expect(model.isRunningScript && model.output == nil)
        #expect(model.escape() && !model.isRunningScript)
    }

    @Test func escapeOnAnotherSearchLeavesItRunning() async throws {
        var said: [String] = []
        let go = bench.folder.appending(path: "go")
        model.say = { text, _ in said.append(text) }
        try await add(["a.sh": header("Backup") + "while [ ! -e '\(go.path)' ]; do sleep 0.05; done; echo saved"])
        model.opened()
        bench.enter("backup")
        model.query = "safari"
        #expect(!model.isRunningScript && model.escape() && model.query.isEmpty)
        model.query = "backup"
        #expect(model.isRunningScript && model.result == "Running", "It can still be stopped from here")
        model.query = ""
        try Data().write(to: go)
        try await eventually("said") { said == ["Backup: saved"] }
    }

    @Test func aFullOneSaysHowItEndedAfterSearchClosed() async throws {
        var said: [String] = []
        let go = bench.folder.appending(path: "go")
        model.say = { text, _ in said.append(text) }
        try await add(["a.sh": header("Early", mode: "fullOutput") + "while [ ! -e '\(go.path)' ]; do sleep 0.05; done; echo early", "b.sh": header("Quick", mode: "fullOutput") + "echo quick"])
        model.opened()
        bench.enter("early")
        bench.enter("quick")
        try await eventually("output") { model.output != nil }
        bench.enter("early")
        #expect(model.isRunningScript && model.output == nil, "Never what the other one printed")
        model.closed()
        try Data().write(to: go)
        for _ in 0..<500 where said.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(said == ["Early: early"])
    }

    @Test func longOutputIsCutWhereItIsSaid() async throws {
        var said: [String] = []
        model.say = { text, _ in said.append(text) }
        try await add(["a.sh": header("Wide", mode: "silent") + "head -c 5000 /dev/zero | tr '\\0' x", "b.sh": header("Huge", mode: "silent") + "yes line | head -c 400000"])
        model.opened()
        bench.enter("wide")
        try await eventually("said") { said.count == 1 }
        #expect(said[0].count < 250)
        bench.enter("huge")
        try await eventually("said") { said.count == 2 }
        #expect(said[1] == "Huge: Done", "The end is not known, and a line from the middle would look like it")
    }

    @Test func quittingEndsWhatRuns() async throws {
        let started = bench.folder.appending(path: "started"), late = bench.folder.appending(path: "late"), runner = ScriptRunner(timeout: .seconds(60))
        try FileManager.default.createDirectory(at: bench.folder, withIntermediateDirectories: true)
        let run = Task { await runner.run("touch '\(started.path)'; sleep 30; touch '\(late.path)'") }
        try await eventually("started") { FileManager.default.fileExists(atPath: started.path) }
        runner.endAll()
        #expect(await run.value?.status.succeeded == false)
        #expect(!FileManager.default.fileExists(atPath: late.path))
    }

    @Test func aPipeInTheFolderIsNotRead() {
        try? FileManager.default.createDirectory(at: bench.folder, withIntermediateDirectories: true)
        let path = bench.folder.appending(path: "pipe.sh").path
        mkfifo(path, 0o600)
        // Reading one waits for whoever writes to it.
        let end = open(path, O_RDWR)
        defer { close(end) }
        #expect(SearchScript(file: path) == nil)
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
