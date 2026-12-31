import AppKit
import Testing
@testable import JPYKit

@MainActor
@Suite struct QuickHandleTests {
    private let bench = QuickBench()
    private var model: QuickModel { bench.model }
    private let safari = "app:/Apps/Safari.app"
    private let key = HotKey(keyCode: 97, modifiers: [.command, .control, .option, .shift])

    private func choose(_ title: String) throws {
        guard case .actions(let item, _) = model.pane else { throw Missing() }
        let all = model.actions(for: item, pastes: true).flatMap { $0 }
        model.runAction(try #require(all.firstIndex { $0.title == title }, "\(all.map(\.title))"), paster: bench.paster)
    }

    private struct Missing: Error {}

    @Test func aKeywordPutsAResultFirst() throws {
        model.query = "saf"
        model.toggleActions()
        try choose("Add a keyword")
        #expect(model.filling?.blank.title == "Keyword")
        bench.enter("  Cal ")
        let found = try #require(model.selected)
        #expect(model.filling == nil && model.failure == nil && model.keyword(of: found) == "Cal")

        model.query = "cal"
        #expect(model.selected?.title == "Safari", "An exact keyword beats the name of Calendar")
        #expect(model.detail(of: found) == "Apps, Cal")
        bench.press()
        #expect(bench.opened == ["/Apps/Safari.app"])

        model.query = "saf"
        model.toggleActions()
        try choose("Change keyword")
        #expect(model.typed == "Cal")
        bench.enter("")
        #expect(bench.preferences.values.searchHandles.isEmpty)
    }

    @Test func oneKeywordFindsOneThing() throws {
        model.save(Snippet(name: "Terms", keyword: "tt", text: "Long"))
        model.query = "saf"
        model.askForKeyword(try #require(model.selected))
        bench.enter("TT")
        #expect(model.failure == "TT already finds Terms." && model.filling != nil && bench.preferences.values.searchHandles.isEmpty)
        #expect(model.escape() && model.filling == nil && model.query == "saf")
    }

    @Test func snippetsKeepTheirOwnKeyword() throws {
        model.save(Snippet(name: "Terms", text: "Long"))
        model.query = "terms"
        model.askForKeyword(try #require(model.selected))
        bench.enter("tt")
        #expect(model.snippets.map(\.keyword) == ["tt"] && bench.preferences.values.searchHandles.isEmpty)
    }

    @Test func aFileIsFoundByItsKeywordAtOnce() throws {
        let file = QuickItem(content: .file(FileEntry(path: "/Docs/Budget 2026.xlsx")))
        model.askForKeyword(file)
        bench.enter("bb")
        model.query = "bb"
        #expect(model.selected?.path == "/Docs/Budget 2026.xlsx")
    }

    @Test func theListMovesAndGoesBackOneStep() throws {
        model.query = "saf"
        model.toggleActions()
        model.moveInActions(by: -1, pastes: true)
        guard case .actions(_, 0) = model.pane else { Issue.record("Stays at the first"); return }
        model.moveInActions(by: 99, pastes: true)
        guard case .actions(let item, let last) = model.pane else { return }
        let all = model.actions(for: item, pastes: true).flatMap { $0 }
        #expect(last == all.count - 1 && all.last?.title == "Restart", "Safari runs, so it can be ended")
        #expect(model.escape() && model.pane == .preview && model.query == "saf")
        model.toggleActions()
        try choose("Quit")
        #expect(bench.quits == ["Safari false"] && bench.dismissals == 1)
    }

    @Test func typingLeavesTheList() {
        model.query = "saf"
        model.toggleActions()
        model.query = "safa"
        #expect(model.pane == .preview)
    }

    @Test func forgetsOneThing() throws {
        bench.enter("saf")
        bench.enter("sla")
        let recent = { model.sections.first { $0.title == "Recent" }?.items.map(\.title) ?? [] }
        model.query = ""
        #expect(recent() == ["Slack", "Safari"])
        model.forget(QuickItem(content: .app(AppEntry(name: "Slack", path: "/Apps/Slack.app"))))
        #expect(recent() == ["Safari"])
    }

    @Test func recordsAShortcutForAResult() throws {
        model.query = "saf"
        let item = try #require(model.selected), action = try #require(item.shortcutAction)
        #expect(model.record(HotKey(keyCode: 97, modifiers: []), for: action, of: item) == .bareKey)
        #expect(model.record(key, for: action, of: item) == nil)
        #expect(bench.preferences.values.shortcutActions.last == .result(safari) && bench.preferences.values.activeShortcut(.result(safari)) == key)
        let clash = bench.preferences.values.namedShortcuts(except: .quick).first { $0.key == key }
        #expect(clash?.name == "Safari")
        #expect(model.record(nil, for: action, of: item) == nil && bench.preferences.values.searchHandles.isEmpty)
    }

    @Test func thingsWithAShortcutElsewhereUseThatOne() {
        #expect(QuickItem(content: .command(.window(.leftHalf))).shortcutAction == .window(.leftHalf))
        #expect(QuickItem(content: .command(.open(.timer))).shortcutAction == .component(.timer))
        #expect(QuickItem(content: .command(.clipboard)).shortcutAction == .clipboard)
        #expect(QuickItem(content: .answer(QuickAnswer(symbol: "", question: "", result: "", copy: ""))).shortcutAction == nil)
    }

    @Test func aShortcutRunsWithoutOpeningSearch() {
        bench.preferences.values.searchHandles = [QuickHandle(id: safari, name: "Safari", shortcut: key), QuickHandle(id: "app:/Else/Old.app", name: "Old", shortcut: key)]
        #expect(model.runShortcut(safari, paster: bench.paster) == .done && bench.opened == ["/Apps/Safari.app"])
        // Not in the list of apps, but still there.
        #expect(model.runShortcut("app:/Else/Old.app", paster: bench.paster) == .done && bench.opened.last == "/Else/Old.app")
        bench.missing = ["/Else/Old.app"]
        #expect(model.runShortcut("app:/Else/Old.app", paster: bench.paster) == .asks)
        model.askWaiting()
        #expect(model.query == "Old" && model.failure == "Old is no longer there.")
    }

    @Test func aShortcutOpensSearchOnlyToAsk() throws {
        let snippet = Snippet(name: "Hello", text: #"Hi {argument name="Name"}"#)
        model.save(snippet)
        let empty = QuickItem(content: .command(.emptyClipboard))
        bench.preferences.values.searchHandles = [QuickHandle(id: "snippet:\(snippet.id.uuidString)", name: "Hello", shortcut: key), QuickHandle(id: empty.id, name: empty.title, shortcut: key)]
        #expect(model.runShortcut("snippet:\(snippet.id.uuidString)", paster: bench.paster) == .asks)
        model.opened()
        #expect(model.filling?.blank.title == "Name")
        bench.enter("Maya")
        #expect(bench.pasteboard.string(forType: .string) == "Hi Maya")

        #expect(model.runShortcut(empty.id, paster: bench.paster) == .asks)
        model.opened()
        #expect(model.question == "Empty the clipboard?")
        model.opened()
        #expect(model.question == nil && model.query.isEmpty, "Asked once")
    }

    @Test func anOldMessageDoesNotOpenSearch() {
        bench.preferences.values.searchHandles = [QuickHandle(id: safari, name: "Safari", shortcut: key), QuickHandle(id: "app:/Else/Old.app", name: "Old", shortcut: key)]
        bench.missing = ["/Else/Old.app"]
        #expect(model.runShortcut("app:/Else/Old.app", paster: bench.paster) == .asks)
        #expect(model.runShortcut(safari, paster: bench.paster) == .done && bench.opened == ["/Apps/Safari.app"])
    }

    @Test func voiceOverHearsWhatOpens() {
        model.query = "saf"
        #expect(model.spoken(pastes: true) == "Safari, Apps")
        model.toggleActions()
        #expect(model.spoken(pastes: true) == "Open")
        model.moveInActions(by: 1, pastes: true)
        #expect(model.spoken(pastes: true) == "Show in Finder")
        guard let item = model.selected, let action = item.shortcutAction else { return }
        model.pane = .recording(item, action)
        #expect(model.spoken(pastes: true) == "Press the new keys for Safari")
        model.pane = .preview
        bench.missing = ["/Apps/Safari.app"]
        bench.press()
        #expect(model.spoken(pastes: true) == "Safari is no longer there.")
    }

    @Test func theListIsOnlyOfferedWhenItHasMore() throws {
        model.query = "2+2"
        #expect(!model.hasMoreActions(try #require(model.selected)), "Copy and Paste stand there already")
        model.query = "saf"
        #expect(model.hasMoreActions(try #require(model.selected)))
    }

    // MARK: While the panel fades

    @Test func nothingElseRunsUntilItIsOpenedAgain() throws {
        model.opened()
        model.query = "saf"
        let item = try #require(model.selected)
        // A double click, then Return.
        model.click(item, paster: bench.paster)
        model.click(item, paster: bench.paster)
        bench.press()
        model.copyPath(item, paster: bench.paster)
        model.copyFile(item, paster: bench.paster)
        model.quit(AppEntry(name: "Safari", path: "/Apps/Safari.app"), reopens: false, paster: bench.paster)
        #expect(bench.opened == ["/Apps/Safari.app"] && bench.dismissals == 1 && bench.copied.isEmpty && bench.quits.isEmpty)
        model.closed()
        model.opened()
        bench.enter("saf")
        #expect(bench.opened.count == 2)
    }

    @Test func aCommandOfJPYAndTheLastBlankRunOnceToo() {
        var commands = 0
        model.perform = { _ in commands += 1 }
        model.opened()
        model.query = "jpy settings"
        for _ in 0..<2 { bench.press() }
        #expect(commands == 1)
        model.save(Snippet(name: "Hello", text: #"Hi {argument name="Name"}"#))
        model.opened()
        bench.enter("hello")
        model.typed = "Maya"
        for _ in 0..<2 { bench.press() }
        #expect(bench.dismissals == 1)
    }

    /// Opened again within a twentieth of a second, the view never left, so nobody says that it was opened.
    @Test func typingAgainMeansItIsOpen() {
        model.opened()
        bench.enter("saf")
        bench.enter("sla")
        #expect(bench.opened == ["/Apps/Safari.app", "/Apps/Slack.app"])
    }

    @Test func aShortcutStillWorksWhileItFades() {
        bench.preferences.values.searchHandles = [QuickHandle(id: safari, name: "Safari", shortcut: key)]
        model.opened()
        bench.enter("sla")
        #expect(model.runShortcut(safari, paster: bench.paster) == .done && bench.opened == ["/Apps/Slack.app", "/Apps/Safari.app"])
        bench.press()
        #expect(bench.opened.count == 2)
    }

    /// The volume leaves Search open, but here Search was closing already.
    @Test func aShortcutThatClosesNothingDoesNotEndTheFade() {
        var steps = 0
        let louder = QuickItem(content: .command(.volume(.up)))
        let model = QuickModel(preferences: bench.preferences, folder: bench.folder, effects: QuickEffects(changeVolume: { _ in steps += 1; return AudioState(level: 0.5, isMuted: false) }, copy: { _ in }), finder: StubFiles())
        model.perform = { _ in }
        bench.preferences.values.searchHandles = [QuickHandle(id: louder.id, name: louder.title, shortcut: key)]
        model.opened()
        model.run(louder, paster: bench.paster)
        model.copyPath(QuickItem(content: .app(AppEntry(name: "Safari", path: "/Apps/Safari.app"))), paster: bench.paster)
        _ = model.runShortcut(louder.id, paster: bench.paster)
        model.run(louder, paster: bench.paster)
        #expect(steps == 2)
    }

    @Test func whatStaysOpenCanRunAgain() {
        var steps = 0
        let model = QuickModel(preferences: bench.preferences, folder: bench.folder, effects: QuickEffects(changeVolume: { _ in steps += 1; return AudioState(level: 0.5, isMuted: false) }), finder: StubFiles())
        model.perform = { _ in }
        model.opened()
        model.query = "volume up"
        for _ in 0..<3 { model.selected.map { model.run($0, paster: bench.paster) } }
        #expect(steps == 3)
    }

    @Test func eachResultGetsItsOwnNumber() {
        var numbers = HotKeyCenter.Numbers()
        let given = [HotKeyCenter.Action.quick, .result("a"), .result("b"), .result("a")].map { numbers.number(of: $0) }
        #expect(Set(given).count == 3 && given[1] == given[3])
        #expect(numbers.action(given[2]) == .result("b") && numbers.action(0) == nil && numbers.action(9999) == nil)
    }
}
