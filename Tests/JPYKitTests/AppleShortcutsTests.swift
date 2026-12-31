import Foundation
import Testing
@testable import JPYKit

/// None of these reads or runs a real shortcut. A small script in a folder of its own takes the place of the program of macOS.
@MainActor @Suite struct AppleShortcutsTests {
    private let folder = URL.temporaryDirectory.appending(path: "jpy-shortcuts-\(UUID().uuidString)")
    private static let ids = (0..<4).map { "0F0C7A5E-1B1D-4E6C-9A53-00000000000\($0)" }
    private let backup = AppleShortcut(id: ids[0], name: "Back up photos"), other = AppleShortcut(id: ids[1], name: "Start work")

    /// Writes down what it was asked, then lists, or does what `body` says with the identifier in $2.
    private func standIn(_ body: String = "echo", list: String? = nil) throws -> ShortcutsProgram {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "shortcuts")
        try (list ?? "Back up photos (\(Self.ids[0]))\nStart work (\(Self.ids[1]))\n").write(to: folder.appending(path: "list"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\ncd '\(folder.path)'\necho \"$@\" >> asked\n[ \"$1\" = list ] && { cat list; exit; }\n\(body)\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return ShortcutsProgram(file: file, patience: 0.3)
    }

    private var asked: [String] { ((try? String(contentsOf: folder.appending(path: "asked"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    private func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: name).path) }

    // MARK: What it says

    @Test func readsNamesAndIdentifiers() {
        let found = AppleShortcut.list("Back up photos (\(Self.ids[0]))\nCosts (2026) (\(Self.ids[1]))\nNo identifier\nWrong (0F0C7A5E)\nAgain (\(Self.ids[0]))\n\n")
        #expect(found == [backup, AppleShortcut(id: Self.ids[1], name: "Costs (2026)")])
        let odd = AppleShortcut.list("\u{1B}[31mRed\u{202E}\u{0}\ttab (\(Self.ids[0]))\n\u{200B} (\(Self.ids[1]))\n\(String(repeating: "long ", count: 5000))(\(Self.ids[2]))")
        #expect(odd.map(\.name).allSatisfy { name in name.count <= AppleShortcut.nameLimit && !name.unicodeScalars.contains { $0.properties.generalCategory == .control || $0 == "\u{202E}" } }, "\(odd)")
        #expect(odd.count == 3 && odd[1].name == "Shortcut")
    }

    @Test func onlyAShortTextIsAnAnswer() {
        #expect(AppleShortcut.answer(Data("  84%\n".utf8)) == "84%" && AppleShortcut.answer(Data("Grüße 👋".utf8)) == "Grüße 👋")
        for nothing in ["", "\n \n", "one\ntwo", String(repeating: "x", count: 41), String(repeating: "x", count: 100_000)] { #expect(AppleShortcut.answer(Data(nothing.utf8)) == nil) }
        #expect(AppleShortcut.answer(Data([0x89, 0x50, 0x4E, 0x47, 0x0D])) == nil, "A picture")
        #expect(AppleShortcut.answer(Data("a\u{1B}[2J\u{202E}b".utf8))?.contains("\u{1B}") == false)
    }

    // MARK: The program

    @Test func nothingIsHandedOver() async throws {
        let program = try standIn("cat > input; echo 84%")
        #expect(await program.list() == [backup, other])
        #expect(await program.run(backup) == .done("84%"))
        #expect(asked == ["list --show-identifiers", "run \(Self.ids[0]) --output-path -"])
        #expect(try Data(contentsOf: folder.appending(path: "input")).isEmpty)
        #expect(await program.run(AppleShortcut(id: "--help", name: "Back up photos")) == .failed)
        #expect(asked.count == 2, "What is no identifier never gets there")
    }

    @Test func saysWhenItFails() async throws {
        #expect(await (try standIn("echo half; exit 1")).run(backup) == .failed)
        #expect(await ShortcutsProgram(file: folder.appending(path: "missing")).run(backup) == .failed)
        #expect(await ShortcutsProgram(file: folder.appending(path: "missing")).list() == nil)
    }

    @Test func aPictureOfAnySizeIsReadToItsEnd() async throws {
        #expect(await (try standIn("head -c 3000000 /dev/zero; touch written")).run(backup) == .done(nil))
        #expect(exists("written"))
    }

    @Test func aListThatNeverComesIsGivenUp() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var program = try standIn()
        try "#!/bin/sh\nexec sleep 60\n".write(to: program.file, atomically: false, encoding: .utf8)
        program.listLimit = .milliseconds(100)
        #expect(await program.list() == nil)
    }

    // MARK: Running

    private func started(_ body: String) async throws -> (AppleShortcuts, () -> [String]) {
        let shortcuts = AppleShortcuts(program: try standIn(body))
        var said: [String] = []
        shortcuts.say = { said.append("\($0.name): \($1.text) \($1.works)") }
        shortcuts.run(backup)
        return (shortcuts, { said })
    }

    @Test func saysHowItWentOnce() async throws {
        let (shortcuts, said) = try await started("echo 3 pictures")
        #expect(shortcuts.isRunning(backup))
        shortcuts.run(backup)
        try await eventually("ended") { !shortcuts.isRunning(backup) }
        #expect(said() == ["Back up photos: 3 pictures true"] && asked.count == 1 && shortcuts.results[backup.id]?.text == "3 pictures")
        shortcuts.forgetResults()
        #expect(shortcuts.results.isEmpty)
    }

    /// The program ends the shortcut when it is asked to, so it has to be asked.
    @Test func stoppingAsksFirst() async throws {
        let (shortcuts, said) = try await started("trap 'touch asked-to-stop; exit 1' INT; touch ready; while :; do sleep 0.02; done")
        try await eventually("ready") { exists("ready") }
        shortcuts.stop(backup)
        #expect(shortcuts.runs[backup.id]?.isStopping == true)
        try await eventually("stopped") { !shortcuts.isRunning(backup) }
        #expect(exists("asked-to-stop") && said().isEmpty && shortcuts.results[backup.id]?.text == "Stopped")
    }

    @Test func aDoubleClickStartsItOnce() async throws {
        let shortcuts = AppleShortcuts(program: try standIn())
        shortcuts.toggle(backup)
        shortcuts.toggle(backup)
        #expect(shortcuts.runs[backup.id]?.isStopping == false)
        try await eventually("ended") { !shortcuts.isRunning(backup) }
        #expect(asked.count == 1 && shortcuts.results[backup.id]?.text == "Done")
    }

    @Test func oneThatDoesNotListenIsEnded() async throws {
        let (shortcuts, _) = try await started("trap '' INT; touch ready; while :; do sleep 0.02; done")
        try await eventually("ready") { exists("ready") }
        shortcuts.stop(backup)
        try await eventually("stopped") { !shortcuts.isRunning(backup) }
    }

    @Test func stoppedBeforeItBeganItNeverRuns() async throws {
        let (shortcuts, _) = try await started("touch ran")
        shortcuts.stop(backup)
        try await eventually("stopped") { !shortcuts.isRunning(backup) }
        #expect(!exists("ran") && shortcuts.results[backup.id]?.text == "Stopped")
    }

    // MARK: Tools

    private func tools(_ shortcuts: AppleShortcuts) -> ToolsModel {
        ToolsModel(awake: KeepAwake(defaults: nil), colors: ColorPicker(defaults: nil, sample: { _ in }, write: { _ in }), microphone: Microphone(defaults: nil), shortcuts: shortcuts)
    }

    @Test func aButtonSurvivesANewName() async throws {
        let shortcuts = AppleShortcuts(program: try standIn()), tools = tools(shortcuts)
        tools.preferences.values.toolsOptions.add(backup)
        #expect(tools.options.tools.last == .shortcut(backup.id) && tools.options.title(.shortcut(backup.id)) == "Back up photos")
        #expect(!shortcuts.isGone(backup), "Nobody has looked yet")
        try "Archive (\(Self.ids[0]))".write(to: folder.appending(path: "list"), atomically: true, encoding: .utf8)
        await shortcuts.load()
        #expect(tools.options.title(.shortcut(backup.id)) == "Archive" && !shortcuts.isGone(backup))
        try "Start work (\(Self.ids[1]))".write(to: folder.appending(path: "list"), atomically: true, encoding: .utf8)
        await shortcuts.load()
        #expect(shortcuts.isGone(backup) && tools.options.title(.shortcut(backup.id)) == "Archive")
        tools.preferences.values.toolsOptions.set(.shortcut(backup.id), shown: false)
        #expect(tools.options == ToolsOptions(), "Its name goes with it")
    }

    @Test func aFailedListIsNotAnEmptyOne() async throws {
        let shortcuts = AppleShortcuts(program: ShortcutsProgram(file: folder.appending(path: "missing")))
        await shortcuts.load()
        #expect(shortcuts.listing == .failed && !shortcuts.isGone(backup))
    }

    @Test func buttonsAreSavedAndStayOnThisMac() throws {
        var values = PreferenceValues()
        values.toolsOptions.add(backup)
        #expect(Preferences.decode(Preferences.encode(values)).toolsOptions == values.toolsOptions)
        let odd = Preferences.decode(Data(#"{"toolsOptions":{"tools":["awake","shortcut:--help"]}}"#.utf8))
        #expect(odd.toolsOptions.tools == ToolsOptions().tools)

        let fields = SetupFile(Setup(name: "Mine", fields: values.fields)).fields
        #expect(fields["toolsOptions.tools"] as? [String] == ["awake", "color", "microphone"] && fields["toolsOptions.shortcuts"] == nil)
        #expect(!String(decoding: SetupFile(Setup(name: "Mine", fields: values.fields)).data, as: UTF8.self).contains(backup.id))
    }

    // MARK: Search

    @Test func isFoundByNameAndRunFromSearch() async throws {
        let bench = QuickBench(), shortcuts = AppleShortcuts(program: try standIn("while [ ! -e go ]; do sleep 0.02; done; echo 12 files"))
        var said: [String] = []
        shortcuts.say = { said.append("\($0.name): \($1.text)") }
        bench.model.shortcuts = shortcuts
        bench.model.opened()
        #expect(shortcuts.listing == .unread, "Not before somebody types")
        bench.model.query = "back up"
        try await eventually("found") { bench.model.items.contains { $0.title == "Back up photos" } }
        bench.model.query = "back"
        let item = try #require(bench.model.items.first { $0.title == "Back up photos" })
        #expect(asked.count == 1, "Once for each visit")
        #expect(item.spoken == "Back up photos, Shortcut" && bench.model.primaryTitle(item, pastes: true) == "Run")

        bench.model.run(item, paster: bench.paster)
        #expect(bench.dismissals == 1 && shortcuts.isRunning(backup))
        bench.model.run(item, paster: bench.paster)
        #expect(shortcuts.runs[backup.id]?.isStopping == false, "Two Returns run it once")
        #expect(bench.model.primaryTitle(item, pastes: true) == "Stop")
        try Data().write(to: folder.appending(path: "go"))
        try await eventually("said") { said == ["Back up photos: 12 files"] }
        #expect(bench.model.hasUsed(item))
    }

    @Test func aSecondVisitStopsOneThatRuns() async throws {
        let bench = QuickBench(), shortcuts = AppleShortcuts(program: try standIn("touch ready; exec sleep 60"))
        bench.model.shortcuts = shortcuts
        await shortcuts.load()
        let item = QuickItem(content: .shortcut(backup))
        bench.model.run(item, paster: bench.paster)
        try await eventually("ready") { exists("ready") }
        bench.model.opened()
        bench.model.query = "back up"
        bench.press()
        try await eventually("stopped") { !shortcuts.isRunning(backup) }
        #expect(bench.dismissals == 1, "Search stays, so its row says Run again")
    }

    /// The first list can arrive between the last letter and Return.
    @Test func aListThatArrivesLateDoesNotMoveTheChoice() async throws {
        let bench = QuickBench(), shortcuts = AppleShortcuts(program: try standIn(list: "Safari (\(Self.ids[0]))\nSafari tabs (\(Self.ids[1]))"))
        bench.model.shortcuts = shortcuts
        bench.model.query = "safari"
        let chosen = bench.model.selectedID
        try await eventually("found") { bench.model.items.contains { $0.title == "Safari tabs" } }
        #expect(chosen?.hasSuffix("/Apps/Safari.app") == true && bench.model.selectedID == chosen)
    }

    @Test func hiddenInSettingsItIsNeverRead() async throws {
        let bench = QuickBench(), shortcuts = AppleShortcuts(program: try standIn())
        bench.model.shortcuts = shortcuts
        bench.model.options.hidden = [.shortcuts]
        bench.model.opened()
        bench.model.query = "back up"
        #expect(shortcuts.listing == .unread && asked.isEmpty)
    }

    @Test func keysRunItBeforeTheListWasRead() async throws {
        let bench = QuickBench(), shortcuts = AppleShortcuts(program: try standIn("exec sleep 60")), id = "shortcut:\(backup.id)"
        bench.model.shortcuts = shortcuts
        bench.preferences.values.searchHandles = [QuickHandle(id: id, name: "Back up photos", shortcut: HotKey(keyCode: 4, modifiers: [.control, .option])), QuickHandle(id: "shortcut:--help", name: "Odd", keyword: "odd")]
        #expect(bench.model.runShortcut(id, paster: bench.paster) == .done && shortcuts.isRunning(backup))
        #expect(bench.model.runShortcut(id, paster: bench.paster) == .done && shortcuts.runs[backup.id]?.isStopping == false)
        #expect(bench.model.runShortcut("shortcut:--help", paster: bench.paster) == .asks)
        shortcuts.stop(backup)
        try await eventually("stopped") { !shortcuts.isRunning(backup) }
    }
}
