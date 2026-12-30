import AppKit
import Testing
@testable import JPYKit

/// A Search that touches nothing, and what it would have done.
@MainActor
final class QuickBench {
    let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-bench-\(UUID().uuidString)")
    let preferences = Preferences(defaults: nil), pasteboard = NSPasteboard.withUniqueName()
    var opened: [String] = [], shown: [String] = [], copied: [String] = [], dismissals = 0, steps: [Int] = [], quits: [String] = [], missing: Set<String> = [], definitions: [String: String] = [:]
    var clipboard: String? = "copied"
    let translations = FakeTranslations()
    var rates: String? = CurrencyTests.file, requests = 0, ports: [UInt16] = [], ended: [pid_t] = []

    private(set) lazy var model: QuickModel = {
        var effects = QuickEffects()
        effects.exists = { [unowned self] in !missing.contains($0) }
        effects.isRisky = { $0.hasSuffix(".command") }
        effects.openApp = { [unowned self] in opened.append($0) }
        effects.showInFinder = { [unowned self] in shown.append($0) }
        effects.open = { [unowned self] in opened.append($0.isFileURL ? $0.path : $0.absoluteString) }
        effects.openWith = { [unowned self] in opened.append("\($0.path) with \($1)") }
        effects.runningApps = { [AppEntry(name: "Safari", path: "/Apps/Safari.app")] }
        effects.quit = { [unowned self] in quits.append("\($0.name) \($1)") }
        effects.clipboard = { [unowned self] in clipboard }
        effects.define = { [weak self] in self?.definitions[$0] }
        effects.copy = { [unowned self] in copied.append($0) }
        effects.copyAnswer = { [unowned self] in copied.append($0.copy) }
        effects.programs = { [unowned self] port in
            ports.append(port)
            return port == 3000 ? [PortProgram(pid: 7, name: "node", port: port, folder: "~/shop")] : port == 5000 ? [PortProgram(pid: 8, name: "ControlCenter", port: port, isPartOfMacOS: true)] : []
        }
        effects.end = { [unowned self] in ended.append($0.pid); return true }
        effects.copyFile = { [unowned self] in copied.append("file \($0)") }
        let model = QuickModel(preferences: preferences, folder: folder, effects: effects, finder: StubFiles(), translator: translations.translator(), rates: ExchangeRates(folder: folder) { [unowned self] request in
            requests += 1
            guard let rates else { throw URLError(.notConnectedToInternet) }
            return (Data(rates.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        model.links = []
        model.perform = { _ in }
        model.setApps(["Safari", "Slack", "Calendar", "Code"].map { AppEntry(name: $0, path: "/Apps/\($0).app") })
        return model
    }()

    private(set) lazy var paster = Paster(preferences: preferences, front: .init(app: { 1 }, canPaste: { true }, pasteboard: { [pasteboard] in pasteboard }, isAccepted: { true }, pressKeys: {},
                                                                                  stepBack: { [unowned self] in steps.append($0) })) { [unowned self] in dismissals += 1 }

    /// Types and presses Return.
    func enter(_ text: String, secondary: Bool = false) {
        model.typed = text
        press(secondary: secondary)
    }

    func press(secondary: Bool = false) {
        if model.filling != nil { return model.fill(secondary: secondary, paster: paster) }
        if let item = model.selected { model.run(item, secondary: secondary, paster: paster) }
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

@Suite struct TemplateTests {
    private let source = Template.Source(date: Date(timeIntervalSince1970: 1_655_300_679), locale: Locale(identifier: "en_US"), zone: TimeZone(identifier: "UTC")!) { "Copy \($0)" }
    private func fill(_ text: String, _ values: [String: String] = [:], in place: Template.Place = .snippet) -> String { Template(text, for: place).filled(values, from: source).text }

    @Test(arguments: [
        (#"{date format="yyyy-MM-dd"}"#, "2022-06-15"), (#"{date format=“MMMM yyyy”}"#, "June 2022"), (#"{date format="yyyy-MM-dd" offset="+3M -5d"}"#, "2022-09-10"),
        (#"{time offset="+3h +30m" format="HH:mm"}"#, "17:14"), ("{day}", "Wednesday"), ("{day offset=-3d}", "Sunday"), (#"{date locale="fr-FR"}"#, "15 juin 2022"),
        ("{clipboard}", "Copy 0"), ("{clipboard offset=2}", "Copy 2"), ("{clipboard | uppercase}", "COPY 0"), ("{clipboard | lowercase | percent-encode}", "copy%200"),
        (#"{argument name="Tone" default="happy"}"#, "happy"), (#"{argument name="Tone" default="happy" | uppercase}"#, "HAPPY"),
    ])
    func fillsInWhatRaycastDoes(_ text: String, _ expected: String) { #expect(fill(text) == expected) }

    @Test(arguments: ["{dates}", "{date offset=tomorrow}", "{date wrong=1}", "{clipboard | shout}", "{selection}", "{query}", "{", "{}", "{ date }", "let x = {date: 1}"])
    func leavesTheRestAlone(_ text: String) { #expect(fill(text) == text && Template(text, for: .snippet).isPlain) }

    @Test func namesOneBlankOnce() {
        let blanks = Template(#"{argument name="who"}, {argument} {argument} {argument name="who"} {argument name="tone" options="kind, short"}"#, for: .snippet).blanks
        #expect(blanks.map(\.title) == ["Who", "Blank 2", "Blank 3", "Tone"] && blanks[3].choices == ["kind", "short"])
        #expect(fill(#"{argument name="who"}, {argument name="who"}"#, ["who": "{date}"]) == "{date}, {date}")
    }

    @Test func countsBackToTheCaret() {
        let text = Template("Dear {cursor},\n\nSam {cursor}👨‍👩‍👧", for: .snippet).filled(from: source)
        #expect(text.text == "Dear ,\n\nSam 👨‍👩‍👧" && text.stepsBack == 8)
        #expect(Template("No caret", for: .snippet).filled(from: source).stepsBack == 0)
    }

    @Test func aBlankCannotChangeAnAddress() {
        #expect(fill("https://x.com/{argument}?a=1", ["blank 1": "../b?c#d"], in: .link) == "https://x.com/..%2Fb%3Fc%23d?a=1")
        #expect(fill("~/My files/{argument}", ["blank 1": "New york"], in: .path) == "~/My files/New york")
    }
}

@MainActor @Suite struct QuickBlanksTests {
    private let bench = QuickBench()
    private var model: QuickModel { bench.model }
    private let repository = QuickLink(name: "Repository", keyword: "repo", address: #"https://github.com/{argument name="owner"}/{argument name="repository" default="docs"}"#)

    @Test func asksForOneBlankAfterTheOther() {
        model.links = [repository]
        bench.enter("repo")
        #expect(model.filling?.blank.title == "Owner" && bench.opened.isEmpty && bench.dismissals == 0)
        bench.press()
        #expect(model.failure == "Owner is still empty.")
        bench.enter("apple")
        #expect(model.failure == nil && model.filling?.blank.title == "Repository")
        #expect(model.preview(repository) == "https://github.com/apple/docs")
        bench.enter("swift")
        #expect(bench.opened == ["https://github.com/apple/swift"] && bench.dismissals == 1)
    }

    @Test func wordsBehindTheKeywordFillTheFirstBlank() {
        model.links = [repository]
        bench.enter("repo apple")
        #expect(bench.opened == ["https://github.com/apple/docs"], "The other one has a usual value")
        bench.enter("repo", secondary: true)
        bench.enter("sam")
        bench.press()
        #expect(bench.copied == ["https://github.com/sam/docs"])
    }

    @Test func escapeGoesBackToTheResults() {
        model.links = [repository]
        bench.enter("repo")
        model.typed = "apple"
        #expect(model.query == "repo" && model.escape() && model.filling == nil && model.typed == "repo")
        #expect(model.escape() && model.query.isEmpty)
    }

    @Test func tabMovesBetweenBlanksAndKeepsWhatWasTyped() {
        model.links = [repository]
        bench.enter("repo")
        model.typed = "apple"
        model.moveInFilling(by: 1)
        #expect(model.filling?.blank.title == "Repository" && model.typed.isEmpty)
        model.moveInFilling(by: -1)
        #expect(model.typed == "apple")
        model.moveInFilling(by: -1)
        #expect(model.typed == "apple")
    }

    @Test func choicesAreFoundByTyping() async throws {
        model.save(Snippet(name: "Reply", keyword: ";r", text: #"{argument name="tone" options="kind, short, formal" default="short"}: {cursor}!"#))
        bench.enter(";r")
        #expect(model.filling?.choices == ["kind", "short", "formal"] && model.filling?.choice == 1 && model.spokenSelection == "Tone, short")
        model.typed = "zz"
        bench.press()
        #expect(model.failure == "Choose one from the list." && bench.dismissals == 0)
        bench.enter("for")
        #expect(bench.pasteboard.string(forType: .string) == "formal: !" && bench.dismissals == 1)
        try await eventually("The caret goes back") { bench.steps == [1] }
    }

    @Test func aSearchAddressStillOpensTheSiteAtOnce() {
        model.links = [QuickLink(name: "Example", keyword: "ex", address: "https://example.com/?q={query}"), repository]
        bench.enter("ex")
        #expect(bench.opened == ["https://example.com/"])
        model.links = [repository, model.links[0]]
        model.query = "nothing like this"
        #expect(model.items.map(\.title) == ["Search Repository for “nothing like this”"], "Only its first blank is needed")
    }

    @Test func opensFoldersAndWithAnotherApp() {
        let home = NSHomeDirectory()
        model.links = [QuickLink(name: "Project", address: "~/Projects/my app", app: "Code"), QuickLink(name: "Papers", address: "~/Papers"), QuickLink(name: "Runs", address: "/x/run.command"),
                       QuickLink(name: "Lost", address: "~/Lost", app: "Gone"), QuickLink(name: "Website", address: "https://example.com", app: "Safari")]
        for name in ["project", "papers", "runs", "website"] { bench.enter(name) }
        #expect(bench.opened == ["\(home)/Projects/my app with /Apps/Code.app", "\(home)/Papers", " with /Apps/Safari.app"])
        #expect(bench.shown == ["/x/run.command"], "What can run something is only shown")
        bench.enter("lost")
        #expect(model.failure == "Gone is not on this Mac. Choose another app in Settings.")
        bench.missing = ["\(home)/Papers"]
        bench.enter("papers")
        #expect(model.failure == "Papers is no longer there.")
        #expect(model.links.allSatisfy(\.isComplete) && model.links[0].isFile && !model.links[0].opensApp)
    }

    @Test func aCopyIsSeenBeforeItIsSent() {
        let link = QuickLink(name: "Translate", keyword: "tr", address: "https://example.com/?q={clipboard}")
        let other = QuickLink(name: "Trello", address: "https://trello.com")
        model.links = [link, other]
        bench.clipboard = "my secret plan"
        let item = QuickItem(content: .link(link, query: ""))
        #expect(QuickPreview.note(link, "", model) == "https://example.com/?q=my secret plan\nWith what you copied.")

        model.query = "tr"
        model.select(QuickItem(content: .link(other, query: "")).id)
        model.run(item, paster: bench.paster)
        #expect(bench.opened.isEmpty && model.selected?.id == item.id, "Its digit only chooses it")
        model.query = "t"
        model.select(QuickItem(content: .link(other, query: "")).id)
        model.click(item, paster: bench.paster)
        #expect(bench.opened.isEmpty && model.selected?.id == item.id)
        model.click(item, paster: bench.paster)
        #expect(bench.opened == ["https://example.com/?q=my%20secret%20plan"])

        bench.preferences.values.searchHandles = [QuickHandle(id: item.id, name: "Translate", shortcut: HotKey(keyCode: 4, modifiers: [.control, .option]))]
        #expect(model.runShortcut(item.id, paster: bench.paster) == .asks)
        model.opened()
        #expect(bench.opened.count == 1 && model.selected?.id == item.id)

        model.links = [QuickLink(name: "Ask", keyword: "ask", address: "https://example.com/?q={query}&with={clipboard}")]
        model.query = "nothing like this"
        #expect(model.items.isEmpty, "Never the row for whatever was typed")
        model.query = "ask why"
        #expect(QuickPreview.note(model.links[0], "why", model) == "https://example.com/?q=why&with=my secret plan\nWith what you copied.")
    }

    @Test func aWebSearchNeverUsesAFolder() {
        model.links = [QuickLink(name: "Folder", address: "~/{query}"), QuickLink(name: "App", address: "things:///add?title={query}")]
        model.query = "nothing like this"
        #expect(model.items.isEmpty)
    }
}
