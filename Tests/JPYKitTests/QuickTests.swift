import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import JPYKit

private let us = Locale(identifier: "en_US")
private let german = Locale(identifier: "de_DE")

@Suite struct CalculatorTests {
    private func value(_ text: String, _ locale: Locale = us) -> String? {
        guard case .success(let value) = Calculator.evaluate(text, locale: locale) else { return nil }
        return Calculator.format(value, locale: locale)
    }

    @Test func readsTheDigitsPeopleType() {
        let arabic = Locale(identifier: "ar_EG"), german = Locale(identifier: "de_DE")
        #expect(Calculator.evaluate("٣+٤", locale: arabic) == .success(7))
        #expect(Calculator.evaluate("१२*२", locale: Locale(identifier: "hi_IN")) == .success(24))
        #expect(Calculator.evaluate("١٫٥+١", locale: arabic) == .success(2.5))
        #expect(Calculator.evaluate("1,5+1", locale: german) == .success(2.5))
        #expect(Calculator.evaluate("5²", locale: german) == .failure(.notASum), "Never 52.")
    }

    @Test(arguments: [
        ("0.1+0.2", "0.3"), ("2+3*4", "14"), ("(2+3)*4", "20"), ("2^10", "1,024"), ("2^3^2", "512"), ("-2^2", "-4"), ("2^-2", "0.25"),
        ("9^0.5", "3"), ("2**3", "8"), ("10/4", "2.5"), ("1/3*3", "1"), ("7 x 6", "42"), ("8÷2", "4"), ("2(3+4)", "14"), ("--3", "3"),
        ("200+10%", "220"), ("200-10%", "180"), ("20% of 80", "16"), ("50%", "0.5"), ("200*10%", "20"), ("1,234.5+1", "1,235.5"), ("=1+1", "2"),
    ])
    func works(_ sum: String, _ expected: String) { #expect(value(sum) == expected) }

    @Test func forgivesUnfinishedSums() {
        #expect(value("12*") == "12")
        #expect(value("12*(3+4") == "84")
        #expect(value("12*(3+") == "36")
    }

    @Test func explainsWhatItCannotDo() {
        #expect(Calculator.evaluate("5/0", locale: us) == .failure(.divisionByZero))
        #expect(Calculator.evaluate("0^-1", locale: us) == .failure(.divisionByZero))
        #expect(Calculator.evaluate("9^9^9", locale: us) == .failure(.tooLarge))
        for text in ["", "()", "2)", "1.2.3+1", "1,23+1", "3 4", "abc", String(repeating: "(", count: 300)] {
            #expect(Calculator.evaluate(text, locale: us) == .failure(.notASum), "\(text)")
        }
    }

    @Test func readsLocalNumbers() {
        #expect(value("1.234,5+1", german) == "1.235,5")
        #expect(value("1.5+1", german) == "2,5")
    }

    @Test func survivesNoise() {
        var random = Seeded(state: 42)
        for _ in 0..<5000 {
            let text = String((0..<Int.random(in: 1...14, using: &random)).map { _ in "0123456789+-*/^%().,x=".randomElement(using: &random)! })
            if case .success(let value) = Calculator.evaluate(text, locale: us) { _ = Calculator.format(value, locale: us) }
        }
    }
}

@Suite struct AnswerTests {
    private let time = TimeAnswer(now: ISO8601DateFormatter().date(from: "2026-03-11T09:30:00Z")!, zone: TimeZone(identifier: "Europe/London")!, locale: Locale(identifier: "en_GB"))

    @Test(arguments: [
        ("5 km in miles", "3.1069 mi"), ("5km to mi", "3.1069 mi"), ("72f in c", "22.2222 °C"), ("10 cm in in", "3.937 in"), ("5 in in cm", "12.7 cm"),
        ("2*3 kg to lb", "13.2277 lb"), ("90 min in hours", "1.5 hr"), ("100 km/h in mph", "62.1372 mph"), ("10 m2 in ft2", "107.64 ft²"), ("2 weeks in days", "14 days"),
    ])
    func converts(_ text: String, _ expected: String) { #expect(UnitConversion.answer(text, locale: us)?.result == expected) }

    @Test func typedQuantitiesAgreeWithTheirSums() {
        var random = Seeded(state: 19)
        for _ in 0..<32 {
            let hours = Int.random(in: 1...12, using: &random)
            let minutes = Int.random(in: 0...59, using: &random)
            #expect(QuickAction.parse("timer \(hours)h \(minutes)m") == .timer((hours * 60 + minutes) * 60))
            let sum = "\(hours)*60+\(minutes)"
            let expected = hours * 60 + minutes
            #expect(Calculator.evaluate(sum, locale: us) == .success(Decimal(expected)))
            #expect(UnitConversion.answer("\(hours) hr to min", locale: us)?.result == "\(hours * 60) min")
        }
    }

    @Test func ignoresUnitsThatDoNotMatch() {
        for text in ["5 km in kg", "km in miles", "in", "5 in", "sign in to mail", ""] { #expect(UnitConversion.answer(text, locale: us) == nil, "\(text)") }
    }

    @Test(arguments: [
        ("time in tokyo", "18:30"), ("tokyo time", "18:30"), ("3pm tokyo", "6:00"), ("3 pm london in new york", "11:00"),
        ("9:30 in san francisco", "2:30"), ("days until 25 december", "289 days"), ("days until 10 march", "364 days"),
        ("in 3 weeks", "1 April 2026"), ("30 days ago", "9 February 2026"),
    ])
    func tellsTime(_ text: String, _ expected: String) { #expect(time.answer(text)?.result == expected) }

    @Test func ignoresOrdinaryWords() {
        for text in ["time", "25pm tokyo", "days until 31 february 2026", "mail in", "3 tokyo", "time in nowhere"] { #expect(time.answer(text) == nil, "\(text)") }
    }
}

@Suite struct MatchTests {
    private func score(_ query: String, _ name: String) -> Double { SearchText(name).score(SearchText(query)) ?? 0 }

    @Test func ranksCloserMatchesFirst() {
        let ranked = [score("cal", "Cal"), score("cal", "Calendar"), score("cal", "Google Calendar"), score("cal", "Critical")]
        #expect(ranked == ranked.sorted(by: >))
        #expect(ranked.allSatisfy { $0 > 0 })
    }

    @Test func matchesInitialsHumpsAndAccents() {
        #expect(score("vsc", "Visual Studio Code") > 0.8)
        #expect(score("dp", "DiskPilot") > 0.8)
        #expect(score("vis cod", "Visual Studio Code") > 0.7)
        #expect(score("resume", "Résumé") == 1)
        #expect(score("safri", "Safari") > 0.2)
    }

    @Test func dropsLooseMatches() {
        #expect(score("zz", "Pizza") > 0)
        #expect(score("sts", "System Settings Extra Tools") == 0)
        #expect(score("", "Mail") == 0)
        #expect(score("mail", "Maps") == 0)
    }

    @Test func habitFadesAndStaysBounded() {
        var usage = QuickUsage()
        let now = Date(timeIntervalSinceReferenceDate: 0)
        for _ in 0..<50 { usage.record("a", query: "", at: now) }
        #expect(usage.boost("a", query: "s", at: now) <= 0.2)
        #expect(usage.boost("a", query: "s", at: now.addingTimeInterval(QuickUsage.halfLife * 10)) < 0.01)
        for index in 0..<400 { usage.record("\(index)", query: "\(index)", at: now.addingTimeInterval(Double(index))) }
        #expect(usage.entries.count == QuickUsage.limit && usage.picks.count == QuickUsage.limit)
        #expect(usage.recent(2) == ["399", "398"])
    }
}

@Suite struct ShortcutTests {
    private func problem(_ code: Int, _ modifiers: NSEvent.ModifierFlags, taken: Bool = false) -> ShortcutProblem? {
        ShortcutRules.problem(HotKey(keyCode: UInt16(code), modifiers: modifiers),
                              others: [("Clipboard history", HotKey(keyCode: 9, modifiers: [.command, .shift]))],
                              system: [HotKey(keyCode: 49, modifiers: .command)]) { _ in taken }
    }

    @Test func refusesShortcutsThatWouldGetInTheWay() {
        #expect(problem(kVK_ANSI_J, []) == .bareKey)
        #expect(problem(kVK_ANSI_J, .shift) == .bareKey)
        #expect(problem(kVK_ANSI_V, .command) == .commonCommand)
        for key in [kVK_ANSI_K, kVK_ANSI_J, kVK_ANSI_D, kVK_ANSI_Y, kVK_ANSI_1, kVK_ANSI_9, kVK_ANSI_L, kVK_ANSI_Equal, kVK_Tab, kVK_LeftArrow] { #expect(problem(key, .command) == .commonCommand, "\(key)") }
        #expect(problem(kVK_F5, .command) == nil)
        #expect(problem(kVK_ANSI_V, [.command, .shift]) == .usedByJPY("Clipboard history"))
        #expect(problem(kVK_Space, .command) == .usedByMacOS)
        #expect(problem(kVK_ANSI_J, [.command, .option], taken: true) == .usedByAnotherApp)
        #expect(problem(kVK_Space, .option) == nil)
    }

    @Test func offersOnlyFreeShortcuts() {
        let space = HotKey(keyCode: 49, modifiers: .option)
        func labels(taken: Set<String>, system: [HotKey] = []) -> [String] {
            ShortcutRules.free(insteadOf: space, others: [("Notes window", HotKey(keyCode: 49, modifiers: [.control, .option, .command]))], system: system) { taken.contains($0.label) }.map(\.label)
        }
        #expect(labels(taken: []) == ["⌃⌥Space", "⌃⇧Space", "⌥⇧Space"])
        #expect(labels(taken: ["⌃⇧Space"], system: [HotKey(keyCode: 49, modifiers: [.control, .option])]) == ["⌥⇧Space", "⌃⌥⇧Space"])
    }

    @Test func namesKeysInMenuOrder() {
        #expect(HotKey(keyCode: 49, modifiers: [.command, .option, .shift, .control]).label == "⌃⌥⇧⌘Space")
        #expect(HotKey(keyCode: 122, modifiers: .option).label == "⌥F1")
    }
}

@Suite struct QuickActionTests {
    @Test(arguments: [
        ("timer 10", 600), ("timer 90s", 90), ("timer 1h 30m", 5400), ("timer 1h30", 5400), ("10 min timer", 600), ("Timer for 1.5 hours", 5400), ("countdown 5", 300),
    ])
    func readsTimers(_ text: String, _ seconds: Int) { #expect(QuickAction.parse(text) == .timer(seconds)) }

    @Test func readsTheRest() {
        #expect(QuickAction.parse("add task Call Sam tomorrow") == .task("Call Sam tomorrow"))
        #expect(QuickAction.parse("note Buy milk") == .note("Buy milk"))
        #expect(QuickAction.parse("stop timer") == .stopTimer)
        #expect(QuickAction.parse("keep awake") == .awake(.endless))
        #expect(QuickAction.parse("awake for 2 hours") == .awake(.twoHours))
    }

    @Test(arguments: [
        ("awake until 18:00", 18, 0), ("keep awake until 6pm", 18, 0), ("Awake until 6:30 PM", 18, 30), ("awake till 6", 18, 0), ("awake until 18", 18, 0),
        ("awake until 9am", 9, 0), ("awake until 2", 2, 0), ("stay awake until midnight", 0, 0), ("awake until 12 am", 0, 0),
    ])
    func staysAwakeUntilTheNextTimeAClockSaysSo(_ text: String, _ hour: Int, _ minute: Int) throws {
        let calendar = Calendar.current, now = try #require(calendar.date(from: DateComponents(year: 2026, month: 7, day: 8, hour: 14, minute: 20)))
        guard case .awakeUntil(let end) = QuickAction.parse(text, now: now) else { return _ = Issue.record("\(text)") }
        #expect(calendar.dateComponents([.hour, .minute], from: end) == DateComponents(hour: hour, minute: minute))
        #expect(end > now && end <= now + 86_400)
    }

    @Test func aTimeWithoutAmOrPmFollowsTheClockOfTheMac() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-07-08T14:20:00Z"))
        func next(_ text: String, _ locale: String) -> String? { TimeAnswer(now: now, zone: .gmt, locale: Locale(identifier: locale)).next(text).map { $0.ISO8601Format() } }
        #expect(next("6:30", "en_US") == "2026-07-08T18:30:00Z" && next("6:30", "de_DE") == "2026-07-09T06:30:00Z")
        #expect(next("12", "de_DE") == "2026-07-09T00:00:00Z" && next("noon", "en_US") == "2026-07-09T12:00:00Z")
        #expect(["", "24:00", "25", "6:75", "13pm", "tomorrow", "-6", "100"].allSatisfy { next($0, "en_US") == nil })
    }

    @Test func leavesOtherWordsAlone() {
        for text in ["", "timer", "timer 0", "timer 99h", "timer ten", "timer .", "egg timer", "task", "note ", "notes", "awake 7m", "awake until", "awake until later", "focus mode", "focus"] {
            #expect(QuickAction.parse(text) == nil, "\(text)")
        }
    }
}

@Suite struct QuickLinkTests {
    private let search = QuickLink(name: "Example", keyword: "ex", address: "https://example.com/find?q={query}&lang=en#top")

    @Test func aQueryNeverChangesTheAddress() {
        #expect(search.url(for: "a&b=c #1/é")?.absoluteString == "https://example.com/find?q=a%26b%3Dc%20%231%2F%C3%A9&lang=en#top")
        #expect(search.url(for: "{query}")?.absoluteString == "https://example.com/find?q=%7Bquery%7D&lang=en#top")
        #expect(search.url(for: "")?.absoluteString == "https://example.com/")
    }

    @Test func refusesAddressesThatCannotOpen() {
        func opens(_ address: String) -> Bool { QuickLink(name: "x", address: address).isComplete }
        #expect(opens("https://example.com") && opens("things:///add?title={query}"))
        for address in ["", "example.com", "https://", "{query}", "file:///etc/hosts", "javascript:alert(1)"] { #expect(!opens(address), "\(address)") }
        #expect(QuickLink.standard.allSatisfy { $0.isComplete })
    }

    @Test func saysWhenALinkOpensAnApp() {
        #expect(QuickLink(name: "x", address: "shortcuts://run-shortcut?name={query}").opensApp)
        for address in ["https://example.com/?q={query}", "HTTP://example.com", "example.com", ""] { #expect(!QuickLink(name: "x", address: address).opensApp, "\(address)") }
    }

    @Test func readsWhatFollowsTheKeywordOrName() {
        #expect(search.query(in: "ex Swift actors") == "Swift actors")
        #expect(search.query(in: "example cats") == "cats")
        for text in ["ex", "ex ", "exit now", "an ex"] { #expect(search.query(in: text) == nil, "\(text)") }
    }
}

@Suite struct EmojiTests {
    private func find(_ query: String, recent: [String] = []) -> [String] {
        EmojiIndex.shared.matches(query, recent: recent, limit: 30) { _ in 0 }.map(\.text)
    }

    @Test func readsTheQuery() {
        #expect(Emoji.query(in: ":Heart") == "heart" && Emoji.query(in: " :thumbs up ") == "thumbs up" && Emoji.query(in: ":tada:") == "tada" && Emoji.query(in: ":") == "")
        #expect(Emoji.query(in: "5:30") == nil && Emoji.query(in: "") == nil)
    }

    @Test(arguments: [
        ("heart", "❤️"), ("thumbs up", "👍"), ("tada", "🎉"), ("rocket", "🚀"), ("coffee", "☕"), ("thanks", "🙏"), ("shrug", "🤷"), ("right arrow", "→"), ("euro", "€"),
        ("degree", "°"), ("command", "⌘"), ("japan", "🇯🇵"), ("pi", "π"), ("ohm", "Ω"), ("not equal", "≠"), ("check", "✅"), ("fire", "🔥"), ("copyright", "©️"),
    ])
    func findsWhatPeopleMean(_ query: String, _ expected: String) { #expect(find(query).first == expected, "\(find(query).prefix(5))") }

    @Test func recentOnesLead() {
        #expect(find("", recent: ["🐙", "gone"]).prefix(2) == ["🐙", "👍"])
        #expect(find("heart", recent: ["🐙", "💙"]).prefix(2) == ["💙", "❤️"])
        #expect(find("zzqx", recent: ["🐙"]).isEmpty && find("+").isEmpty)
    }

    @Test func everyoneIsWholeAndOnlyThereOnce() {
        let all = EmojiIndex.shared.all
        #expect(all.count > 3000 && Set(all.map(\.text)).count == all.count)
        #expect(all.allSatisfy { $0.text.count == 1 && !$0.name.isEmpty })
        #expect(EmojiIndex.shared["❤️"]?.code == "U+2764")
    }
}

@Suite struct FileFilterTests {
    @Test func aNameCannotChangeTheFilter() {
        #expect(SpotlightFiles.filter(["bud", "20"], opened: false) == #"kMDItemFSName == "bud*"cdw && kMDItemFSName == "20*"cdw"#)
        #expect(SpotlightFiles.filter([#"a" || "*"#], opened: true) == #"kMDItemFSName == "a || *"cdw && kMDItemLastUsedDate == "*""#)
        #expect(SpotlightFiles.filter(["**", ""], opened: true) == nil)
    }

    @Test func leavesOutWhatProgramsMade() {
        #expect(SpotlightFiles.isWanted("/Users/sam/Documents/Budget.pdf"))
        for path in ["/Users/sam/Library/a.txt", "/Users/sam/.config/a", "/Users/sam/web/node_modules/a.js", "/Users/sam/Tool.app", "/Users/sam/Tool.app/Contents/a"] {
            #expect(!SpotlightFiles.isWanted(path), "\(path)")
        }
    }

    @Test func leavesOutPackagesButKeepsWhatSomebodyMeans() {
        for path in ["/Users/sam/go/pkg/mod/golang.org/x/mod@v0.17.0/sumdb/note/note_test.go", "/Users/sam/app/DerivedData/a.o", "/Users/sam/py/site-packages/note.py"] {
            #expect(!SpotlightFiles.isWanted(path), "\(path)")
        }
        for path in ["/Users/sam/Build/Plan.pdf", "/Users/sam/dist/jpy.dmg", "/Users/sam/Pods/Episode 1.mp3"] { #expect(SpotlightFiles.isWanted(path), "\(path)") }
        #expect(FileEntry(path: "/Users/sam/web/dist/notes.js").isLikelyBuilt)
        #expect(!FileEntry(path: "/Users/sam/web/dist/notes.js", lastUsed: .now).isLikelyBuilt && !FileEntry(path: "/Users/sam/Documents/dist").isLikelyBuilt)
    }

    @Test func onlyLooksWhenANameIsLikely() {
        #expect(QuickMatcher.fileWords("budget-2026.pdf") == ["budget", "2026", "pdf"])
        for text in ["b", " ", "12*3", "--"] { #expect(QuickMatcher.fileWords(text) == nil, "\(text)") }
    }
}

actor StubFiles: FileFinder {
    private let all: [FileEntry]
    private(set) var asked: [[String]] = []

    init(_ all: [FileEntry] = []) { self.all = all }

    func files(named words: [String], opened: Bool) -> [FileEntry] {
        if opened { asked.append(words) }
        return all.filter { !opened || $0.lastUsed != nil }
    }
}

/// Answers when a test says so, like Spotlight on a busy Mac.
private actor SlowFiles: FileFinder {
    private var answer: [FileEntry]?

    func finish(_ files: [FileEntry]) { answer = files }

    func files(named words: [String], opened: Bool) async -> [FileEntry] {
        while answer == nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        return answer ?? []
    }
}

@MainActor @Suite final class QuickTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-quick-\(UUID().uuidString)")
    private var opened: [String] = [], shown: [String] = [], copied: [String] = [], commands: [QuickCommand] = [], visited: [String] = [], actions: [QuickAction] = []
    private var dismissals = 0, locks = 0, sleeps = 0, emptied = 0, looks = 0
    private var quits: [String] = []
    private var installed = true
    private var volumes: [VolumeChange] = [], used: [String] = [], forward = 0
    private var level: AudioState? = AudioState(level: 0.5, isMuted: false)
    private var ejected = (text: "Ejected Camera. You can unplug now.", isDone: true)
    private let preferences = Preferences(defaults: nil)
    private lazy var paster = Paster(preferences: preferences) { [unowned self] in dismissals += 1 }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func makeModel(apps: [String] = ["Safari", "Slack", "Calendar", "System Settings"], links: [QuickLink] = [],
                           finder: any FileFinder = StubFiles()) -> QuickModel {
        let effects = QuickEffects(exists: { [unowned self] _ in installed }, isRisky: RiskyFile.isRisky, openApp: { [unowned self] in opened.append($0) },
                                   showInFinder: { [unowned self] in shown.append($0) }, open: { [unowned self] in visited.append($0.absoluteString) },
                                   lockScreen: { [unowned self] in locks += 1; return installed }, sleep: { [unowned self] in sleeps += 1; return installed },
                                   runningApps: { [unowned self] in looks += 1; return ["Safari", "Slack"].map { AppEntry(name: $0, path: "/Apps/\($0).app", version: nil) } },
                                   quit: { [unowned self] in quits.append("\($0.name) \($1)") }, emptyClipboard: { [unowned self] in emptied += 1 },
                                   ejectDisks: { [unowned self] in ejected }, comeForward: { [unowned self] in forward += 1 },
                                   changeVolume: { [unowned self] in volumes.append($0); return level }, outputs: { [OutputDevice(id: 7, name: "Studio Display")] },
                                   useOutput: { [unowned self] in used.append($0.name); return installed }, clipboard: { "copied" }, copy: { [unowned self] in copied.append($0) })
        let model = QuickModel(preferences: preferences, folder: folder, effects: effects, finder: finder, translator: Translator(engine: nil))
        model.links = links
        model.setApps(apps.map { AppEntry(name: $0, path: "/Apps/\($0).app", version: nil) })
        model.perform = { [unowned self] in commands.append($0) }
        return model
    }

    @Test func quitsAndRestartsOnlyAfterASecondReturn() throws {
        let model = makeModel()
        model.query = "safari"
        #expect(model.items.map(\.title) == ["Safari"] && looks == 0, "The name alone means opening it")
        model.query = "quit"
        #expect(Set(model.items.map(\.title)).isSuperset(of: ["Quit Safari", "Quit Slack"]))
        model.query = "quit saf"
        #expect(model.items.map(\.title) == ["Quit Safari"] && looks == 1)
        model.run(model.selected!, paster: paster)
        #expect(quits.isEmpty && dismissals == 0 && model.question == "Quit Safari?" && model.spokenSelection.hasSuffix("Press Return again."))
        model.run(model.selected!, paster: paster)
        #expect(quits.isEmpty, "The second click of a double click")
        model.query = "restart saf"
        #expect(model.question == nil)
        model.confirmDelay = .zero
        model.run(model.selected!, paster: paster)
        model.select(model.selectedID!)
        model.run(model.selected!, paster: paster)
        #expect(quits == ["Safari true"] && dismissals == 1)
        model.query = "quit slack"
        for _ in 0..<2 { model.run(model.selected!, paster: paster) }
        #expect(quits.last == "Slack false")
        #expect(!model.hasUsage, "Never offered before typing")
    }

    @Test func aNumberedCommandShowsItsConfirmationBeforeItCanRun() throws {
        let model = makeModel()
        model.query = "quit"
        let other = try #require(model.numbered.first { $0.id != model.selectedID })
        guard case .command(.quit(let app)) = other.content else { Issue.record("Expected a numbered Quit command"); return }
        model.confirmDelay = .zero
        model.run(other, paster: paster)
        #expect(model.selectedID == other.id && model.question != nil)
        #expect(quits.isEmpty)
        model.run(try #require(model.selected), paster: paster)
        #expect(quits == ["\(app.name) false"])
    }

    @Test func sleepsAtOnceAndEmptiesTheClipboardAfterAsking() {
        let model = makeModel()
        model.confirmDelay = .zero
        model.query = "sleep"
        #expect(model.selected?.title == "Put this Mac to sleep")
        model.run(model.selected!, paster: paster)
        #expect(sleeps == 1 && dismissals == 1)
        model.query = "clear clipboard"
        #expect(model.selected?.title == "Empty the clipboard")
        model.run(model.selected!, paster: paster)
        #expect(emptied == 0)
        // Moving away and back is a new question.
        model.query = "empty clip"
        #expect(model.question == nil)
        for _ in 0..<2 { model.run(model.selected!, paster: paster) }
        #expect(emptied == 1 && dismissals == 2)
        installed = false
        model.query = "sleep"
        model.run(model.selected!, paster: paster)
        #expect(model.failure != nil && dismissals == 2)
    }

    /// The rows of the recording from 30 December: one folder in each checkout of a project.
    @Test func copiesOfAProjectAreOneRow() async throws {
        let tail = "Sources/JPYKit/Activities/Clocks"
        let copies = (0..<12).map { FileEntry(path: "/Users/sam/work/copy\($0)/\(tail)", isFolder: true) }
        let mine = FileEntry(path: "/Users/sam/work/copy9/longer/\(tail)", lastUsed: .now, isFolder: true)
        let model = makeModel(finder: StubFiles(copies + [mine, FileEntry(path: "/Users/sam/Pictures/Clocks.png")]))
        model.query = "clocks"
        #expect(model.selected?.title == "Open Clocks")
        try await eventually("the files") { model.items.contains { $0.title == "Clocks.png" } }
        #expect(model.items.compactMap(\.file?.path) == [mine.path, "/Users/sam/Pictures/Clocks.png"], "The opened one stands for the rest")
        let bills = ["Ana", "Leo"].map { FileEntry(path: "/Users/sam/Work/\($0)/2026/Invoices/March.pdf") }
        let other = makeModel(finder: StubFiles(bills))
        other.query = "march"
        try await eventually("both") { other.items.count == 2 }
    }

    @Test func filesAreAnAsideUnderAGoodAnswerAndBuildOutputComesLast() async throws {
        let model = makeModel(finder: StubFiles((1...5).map { FileEntry(path: "/Files/\($0)/Safari \($0).txt") } + [FileEntry(path: "/web/dist/Report.js"), FileEntry(path: "/Files/Annual Report.pdf")]))
        model.query = "safari"
        try await eventually("the files") { model.items.count > 1 }
        #expect(model.items.compactMap(\.file).count == 3 && model.items.first?.title == "Safari")
        model.query = "safari 4"
        try await eventually("the file") { model.items.contains { $0.title == "Safari 4.txt" } }
        model.query = "report"
        try await eventually("both") { model.items.count == 2 }
        #expect(model.items.map(\.title) == ["Annual Report.pdf", "Report.js"], "Last, not gone")
    }

    @Test func looksAtAFileAndCopiesItsPath() async throws {
        let file = FileEntry(path: "/Files/Budget 2026.xlsx"), model = makeModel(finder: StubFiles([file]))
        var isHeld = false
        model.holdOpen = { isHeld = $0 }
        model.query = "budget"
        try await eventually("the file") { model.selected?.file != nil }
        model.look(at: file)
        #expect(model.preview?.path == file.path && isHeld && forward == 1 && dismissals == 0)
        model.look(at: file)
        #expect(model.preview == nil && !isHeld)
        model.copyPath(QuickItem(content: .file(file)), paster: paster)
        #expect(copied == [file.path] && dismissals == 1)
        installed = false
        model.look(at: file)
        #expect(model.preview == nil && model.failure != nil && forward == 1)
    }

    @Test func stepsTheVolumeAndStaysForMore() {
        let model = makeModel()
        model.query = "volume up"
        #expect(model.selected?.title == "Turn the volume up")
        for _ in 0..<2 { model.run(model.selected!, paster: paster) }
        #expect(volumes == [.up, .up] && dismissals == 0 && model.result == "The volume is 50% now." && model.spokenSelection == model.result)
        model.move(.down)
        #expect(model.result == nil)
        for query in ["volume 40", "set the volume to 40%", "vol 40"] {
            model.query = query
            #expect(model.selected?.title == "Set the volume to 40%", "\(query)")
        }
        model.run(model.selected!, paster: paster)
        #expect(volumes.last == .set(40) && dismissals == 1)
        #expect(VolumeChange(typed: "volume 400") == nil && VolumeChange(typed: "volume") == nil)
        level = nil
        model.query = "mute sound"
        model.run(model.selected!, paster: paster)
        #expect(volumes.last == .mute && model.failure != nil && dismissals == 1)
    }

    @Test func connectsHeadphonesOnlyWhenAsked() async throws {
        let model = makeModel(), buds = Device(id: "a00000000001", name: "Maya's earbuds", kind: .headphones, isConnected: false)
        var looks = 0, asked: [String] = [], outcome: ConnectOutcome? = .notReached
        model.devices = QuickDevices { looks += 1; return [buds, Device(id: "a00000000004", name: "Kitchen", kind: .speaker, isConnected: false)] } connect: { asked.append($0.name); return outcome }
        model.opened()
        model.query = "maya"
        #expect(looks == 0 && !model.sections.flatMap(\.items).contains { $0.title.hasPrefix("Connect") }, "Its name alone connects nothing")
        model.query = "connect"
        try await eventually("found") { model.selected?.title.hasPrefix("Connect ") == true }
        for text in ["connect maya", "connect to maya", "connect headphones", "connect my"] {
            model.query = text
            #expect((model.selected?.title == "Connect Maya's earbuds") == (text != "connect my"), "\(text)")
        }
        model.query = "connect speaker"
        #expect(model.selected?.title == "Connect Kitchen" && looks == 1 && asked.isEmpty)
        model.query = "connect maya"
        let item = try #require(model.selected)
        #expect(!item.isRemembered)
        model.run(item, paster: paster)
        #expect(model.result == "Connecting" && dismissals == 0)
        try await eventually("failed") { model.failure == "Could not connect Maya's earbuds. Check that it is on and near this Mac." }
        outcome = .connected
        model.run(item, paster: paster)
        try await eventually("connected") { model.result == "Connected Maya's earbuds" }
        // Closed meanwhile, the notch says it.
        var said: [String] = []
        model.say = { text, _ in said.append(text) }
        model.query = "connect kitchen"
        model.run(try #require(model.selected), paster: paster)
        model.closed()
        try await eventually("said") { said == ["Connected"] }
        #expect(asked == ["Maya's earbuds", "Maya's earbuds", "Kitchen"] && dismissals == 0)
    }

    @Test func switchesTheSoundOutput() async throws {
        let model = makeModel()
        model.opened()
        try await eventually("the outputs") { model.query = ""; model.query = "sound output"; return model.selected?.title == "Play sound on Studio Display" }
        model.query = "studio display"
        model.run(try #require(model.selected), paster: paster)
        #expect(used == ["Studio Display"] && dismissals == 1)
        installed = false
        model.opened()
        model.query = "studio display"
        model.run(try #require(model.selected), paster: paster)
        #expect(model.failure == "macOS did not switch to Studio Display." && dismissals == 1)
    }

    @Test func ejectsAndSaysHowItWent() async throws {
        let model = makeModel()
        model.query = "eject"
        #expect(model.selected?.title == "Eject all disks")
        model.run(model.selected!, paster: paster)
        #expect(model.result?.hasPrefix("Ejecting") == true)
        try await eventually("done") { model.result == ejected.text }
        ejected = ("Camera in use.", false)
        model.run(model.selected!, paster: paster)
        try await eventually("refused") { model.failure == "Camera in use." }
        #expect(model.result == nil && dismissals == 0)
    }

    @Test func findsAScreenshotByItsWords() throws {
        let model = makeModel(), clipboard = ClipboardModel(preferences: preferences)
        clipboard.loadDemo()
        model.clipboard = clipboard
        model.opened()
        model.query = "this signu"
        let found = try #require(model.selected)
        #expect(found.title == "Signups this week" && found.detail?.hasPrefix("Preview") == true)
        // Not in the middle of a word, not by the app it came from, and not other copies.
        for query in ["ignups", "preview", "quick turnaround", "si"] {
            model.query = query
            #expect(!model.items.contains { if case .picture = $0.content { true } else { false } }, "\(query)")
        }
        model.options.setShown(.pictures, false)
        model.query = "signups"
        #expect(model.items.isEmpty)
    }

    @Test func opensRevealsAndLearns() throws {
        let model = makeModel()
        model.query = "s"
        #expect(model.selected?.title == "Slack")
        let safari = try #require(model.items.first { $0.title == "Safari" })
        model.run(safari, paster: paster)
        model.run(safari, secondary: true, paster: paster)
        #expect(opened == ["/Apps/Safari.app"] && shown == opened && dismissals == 2)
        model.query = ""
        #expect(model.numbered.first?.title == "Safari")
        model.query = "s"
        #expect(model.selected?.title == "Safari")
        let saved = JSONFile<QuickUsage>(url: folder.appending(path: "search-usage.json")).load()
        #expect(saved?.picks["s"] == safari.id)
    }

    @Test func saysWhenAnAppIsGone() {
        let model = makeModel()
        installed = false
        model.query = "slack"
        model.run(model.selected!, paster: paster)
        #expect(opened.isEmpty && dismissals == 0)
        #expect(model.failure == "Slack is no longer there.")
    }

    @Test func answersComeFirstAndCopyPlainNumbers() {
        let model = makeModel()
        model.query = "1200*3"
        #expect(model.sections.first?.title == "Answer")
        model.run(model.selected!, paster: paster)
        #expect(copied == ["3600"])
        model.query = "5/0"
        #expect(model.items.isEmpty && model.emptyReason.title == "You cannot divide by zero")
    }

    @Test func runsCommands() {
        let model = makeModel()
        model.query = "left half"
        model.run(model.selected!, paster: paster)
        model.run(model.selected!, secondary: true, paster: paster)
        #expect(commands == [.window(.leftHalf)])
        model.query = "saf"
        #expect(model.items.first?.title == "Safari", "Before a command with these initials")
        model.query = "calendar"
        #expect(model.items.prefix(2).map(\.title) == ["Calendar", "Open Calendar"])
        model.perform = nil
        #expect(model.items.map(\.title) == ["Calendar"])
    }

    @Test func groupsFollowTheChosenOrder() {
        let model = makeModel(apps: ["Calendar", "Left Handed"])
        model.save(Snippet(name: "Left early", text: "x"))
        model.query = "left h"
        #expect(model.sections.map(\.title) == ["Commands", "Apps"])
        model.options.order = [.snippets, .apps, .commands, .answers]
        #expect(model.sections.map(\.title) == ["Commands", "Apps"])
        model.options.keepsOrder = true
        #expect(model.sections.map(\.title) == ["Apps", "Commands"])
        model.options.setShown(.apps, false)
        #expect(model.sections.map(\.title) == ["Commands"])
        model.query = "2+2"
        #expect(model.sections.map(\.title) == ["Answer"])
        model.options.setShown(.answers, false)
        #expect(model.items.isEmpty)
        model.options.setShown(.snippets, false)
        model.options.setShown(.commands, false)
        #expect(model.options.shown == [.commands])
    }

    @Test func recentThingsCanStayPrivate() {
        let model = makeModel()
        #expect(!model.hasUsage)
        model.query = "safari"
        model.run(model.selected!, paster: paster)
        model.query = ""
        #expect(model.sections.map(\.title) == ["Components", "Recent"] && model.hasUsage)
        model.options.showsRecent = false
        #expect(model.sections.map(\.title) == ["Components"])
        model.options.hidden = [.commands, .snippets]
        #expect(model.items.isEmpty && model.emptyReason.title == "Type to search")
        model.options.showsRecent = true
        model.forgetUsage()
        #expect(model.items.isEmpty && !model.hasUsage)
        #expect(JSONFile<QuickUsage>(url: folder.appending(path: "search-usage.json")).load() == QuickUsage())
    }

    @Test func savedSearchOptionsLoad() throws {
        let model = makeModel()
        model.options.keepsOrder = true
        model.options.hidden = [.snippets]
        let file = JSONFile<QuickOptions>(url: folder.appending(path: "search-options.json"))
        #expect(file.load() == model.options)
        let old = try JSONDecoder().decode(QuickOptions.self, from: Data(#"{"order":["snippets","gone","snippets"],"hidden":["gone"]}"#.utf8))
        #expect(old.order == [.snippets, .answers, .apps, .commands, .agenda, .notes, .files, .pictures, .links, .scripts, .shortcuts] && old.hidden.isEmpty && old.showsRecent && !old.keepsOrder)
        #expect(try JSONDecoder().decode(QuickOptions.self, from: Data("{}".utf8)) == QuickOptions())
    }

    @Test func shortcutsAreCheckedAgainstEachOther() {
        var values = PreferenceValues()
        values.windowsOptions.shortcuts[.fill] = HotKey(keyCode: 36, modifiers: [.control, .option])
        #expect(values.namedShortcuts(except: .quick).map(\.name) == ["Clipboard history", "Full"])
        #expect(values.namedShortcuts(except: .window(.fill)).map(\.name) == ["Search", "Clipboard history"])
    }

    @Test func findsOpensAndRevealsFiles() async throws {
        let old = FileEntry(path: "/Files/Budget 2025.xlsx", lastUsed: nil), recent = FileEntry(path: "/Files/Budget 2026.xlsx", lastUsed: Date())
        let finder = StubFiles([old, recent])
        let model = makeModel(links: QuickLink.standard, finder: finder)
        model.query = "budget"
        #expect(model.selected?.isFallback == true)
        try await eventually("both files") { model.sections.first?.items.count == 2 }
        #expect(model.sections.map(\.title) == ["Files", "Web"])
        #expect(model.selected?.content == .file(recent))
        model.run(model.selected!, paster: paster)
        model.run(model.selected!, secondary: true, paster: paster)
        #expect(visited == ["file:///Files/Budget%202026.xlsx"] && shown == [recent.path])
        // Still there on the next letter, before the new search is back.
        model.query = "budget 2"
        #expect(model.sections.first?.title == "Files")
        installed = false
        model.run(model.selected!, paster: paster)
        #expect(model.failure == "Budget 2026.xlsx is no longer there.")
        model.query = ""
        #expect(model.numbered.first?.title == recent.name)
    }

    @Test func filesThatCanRunAreOnlyShown() async throws {
        let model = makeModel(finder: StubFiles([FileEntry(path: "/Files/invoice.command")]))
        model.query = "invoice"
        try await eventually("the file") { !model.items.isEmpty }
        let item = try #require(model.selected)
        #expect(model.primaryTitle(item, pastes: true) == "Show in Finder" && model.secondaryTitle(item, pastes: true) == nil)
        model.run(item, paster: paster)
        #expect(shown == ["/Files/invoice.command"] && visited.isEmpty)
    }

    @Test func knowsWhatCanRun() throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "Folder"), withIntermediateDirectories: true)
        func make(_ name: String, mode: Int = 0o644) throws -> String {
            let path = folder.appending(path: name).path
            #expect(FileManager.default.createFile(atPath: path, contents: Data(), attributes: [.posixPermissions: mode]))
            return path
        }
        #expect(try !RiskyFile.isRisky(make("Budget.pdf")) && !RiskyFile.isRisky(folder.appending(path: "Folder").path))
        for name in ["a.COMMAND", "b.terminal", "c.pkg", "d.inetloc", "e.mobileconfig", "f.dmg", "g.workflow"] { #expect(RiskyFile.isRisky("/Files/" + name), "\(name)") }
        #expect(try RiskyFile.isRisky(make("invoice", mode: 0o755)))
        let link = folder.appending(path: "Letter.pdf")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "invoice"))
        #expect(RiskyFile.isRisky(link.path))
    }

    @Test func thePrivateClipboardStaysPrivate() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("hunter2", forType: .string)
        #expect(QuickEffects.read(board) == "hunter2")
        board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        #expect(QuickEffects.read(board) == nil)
        QuickEffects.write("3600", to: board)
        #expect(ClipboardReader.isPrivate(board.types ?? []) && ClipboardReader.content(of: board) == nil)
        // Marked as jpy's own, which is no secret.
        #expect(QuickEffects.read(board) == "3600")
    }

    @Test func lateFilesLeaveAChosenRowAlone() async throws {
        let model = makeModel(links: QuickLink.standard, finder: StubFiles([FileEntry(path: "/Files/Safari notes.txt")]))
        model.query = "safari"
        model.move(.down)
        let chosen = model.selectedID
        #expect(chosen != model.items.first?.id)
        try await eventually("the file") { model.sections.contains { $0.title == "Files" } }
        #expect(model.selectedID == chosen && model.sections.first?.title == "Apps")
    }

    /// Closed and opened again at once, the new Search is there before the old one has faded.
    @Test func theOldSearchTakesNothingFromTheNewOne() async throws {
        let model = makeModel(finder: StubFiles([FileEntry(path: "/Files/Report.pdf")]))
        model.opened()
        model.query = "old"
        model.opened()
        #expect(model.query.isEmpty)
        model.query = "rep"
        model.closed()
        try await eventually("the file") { model.items.contains { $0.title == "Report.pdf" } }
        model.closed()
        model.query = "repo"
        model.closed()
        try await Task.sleep(for: .milliseconds(150))
        #expect(!model.items.contains { $0.file != nil }, "Nothing is looked for once all are gone")
    }

    @Test func onlyTheLastQueryIsLookedUp() async throws {
        let finder = StubFiles([FileEntry(path: "/Files/Report.pdf")])
        let model = makeModel(finder: finder)
        for query in ["re", "rep", "repo"] { model.query = query }
        try await eventually("the file") { !model.items.isEmpty }
        let asked = await finder.asked
        #expect(asked == [["repo"]])
        model.options.setShown(.files, false)
        #expect(model.items.isEmpty)
    }

    /// Return is often faster than Spotlight, and until then the web is the only row.
    @Test func aFileNameDoesNotGoToTheWebBeforeTheFilesAreKnown() async throws {
        let finder = SlowFiles(), model = makeModel(links: QuickLink.standard, finder: finder)
        model.fileWait = .seconds(600)
        model.query = "divorce lawyer"
        #expect(model.selected?.id == "web")
        model.run(model.selected!, paster: paster)
        await finder.finish([FileEntry(path: "/Files/Divorce lawyer.pdf")])
        try await eventually("the file") { model.selected?.file != nil }
        try await Task.sleep(for: .milliseconds(100))
        #expect(visited.isEmpty && dismissals == 0, "nor does a file open that nobody has seen")
        model.run(model.selected!, paster: paster)
        #expect(visited == ["file:///Files/Divorce%20lawyer.pdf"])
    }

    @Test func whatStandsInANoteDoesNotGoToTheWebBeforeTheNotesAreRead() async throws {
        let model = makeModel(links: QuickLink.standard), (gate, open) = AsyncStream<Void>.makeStream()
        model.fileWait = .seconds(600)
        model.notes.load = {
            for await _ in gate { break }
            return [.init(url: URL(fileURLWithPath: "/Notes/Private.md"), title: "Private", text: "divorce lawyer 555 0100")]
        }
        model.query = "divorce lawyer"
        #expect(model.selected?.id == "web")
        model.run(model.selected!, paster: paster)
        try await Task.sleep(for: .milliseconds(100))
        #expect(visited.isEmpty)
        open.yield()
        try await eventually("the note") { model.selected?.title == "Private" }
        try await Task.sleep(for: .milliseconds(100))
        #expect(visited.isEmpty)
    }

    @Test func theWebIsSearchedOnceNoFileFits() async throws {
        let finder = SlowFiles(), model = makeModel(links: QuickLink.standard, finder: finder)
        model.fileWait = .seconds(600)
        model.query = "weather lisbon"
        for _ in 0..<2 { model.run(model.selected!, paster: paster) }
        await finder.finish([])
        try await eventually("the web") { !visited.isEmpty }
        try await Task.sleep(for: .milliseconds(100))
        #expect(visited == ["https://www.google.com/search?q=weather%20lisbon"])
    }

    @Test func whileFilesAreUnknownTheWebWaitsForASecondReturn() async throws {
        let model = makeModel(links: QuickLink.standard, finder: SlowFiles())
        model.fileWait = .milliseconds(50)
        model.confirmDelay = .zero
        model.query = "divorce lawyer"
        model.run(model.selected!, paster: paster)
        try await eventually("asks") { model.question != nil || !visited.isEmpty }
        #expect(visited.isEmpty && dismissals == 0)
        #expect(model.question == "Still looking on this Mac. Search the web?" && model.spoken(pastes: true).hasSuffix("Press Return again."))
        #expect(model.rowTitle(model.selected!) == "Press Return again to search the web")
        model.confirmDelay = .seconds(600)
        model.run(model.selected!, paster: paster)
        #expect(visited.isEmpty, "Return was pressed too soon to have read it")
        model.confirmDelay = .zero
        model.run(model.selected!, paster: paster)
        #expect(visited == ["https://www.google.com/search?q=divorce%20lawyer"])
    }

    @Test(arguments: [true, false]) func theQuestionGoesOnceTheFilesAreKnown(_ isFound: Bool) async throws {
        let finder = SlowFiles(), model = makeModel(links: QuickLink.standard, finder: finder)
        model.fileWait = .milliseconds(50)
        model.query = "divorce lawyer"
        model.run(model.selected!, paster: paster)
        try await eventually("asks") { model.question != nil }
        await finder.finish(isFound ? [FileEntry(path: "/Files/Divorce lawyer.pdf")] : [])
        try await eventually("answered") { model.question == nil }
        #expect(visited.isEmpty && (model.selected?.file != nil) == isFound)
        model.run(model.selected!, paster: paster)
        #expect(visited == [isFound ? "file:///Files/Divorce%20lawyer.pdf" : "https://www.google.com/search?q=divorce%20lawyer"], "At once")
    }

    @Test func aWebRowThatIsClickedRunsAtOnce() {
        let model = makeModel(links: QuickLink.standard, finder: SlowFiles())
        model.query = "weather lisbon"
        model.click(model.selected!, paster: paster)
        #expect(visited == ["https://www.google.com/search?q=weather%20lisbon"])
    }

    @Test func aWebRowPickedByItsNumberRunsAtOnce() throws {
        let model = makeModel(links: QuickLink.standard, finder: SlowFiles())
        model.query = "safari"
        let web = try #require(model.numbered.first { $0.id == "web" })
        #expect(model.selectedID != web.id)
        model.run(web, paster: paster)
        #expect(visited == ["https://www.google.com/search?q=safari"])
    }

    @Test func aSearchThatWaitsForFilesEndsWithTheVisit() async throws {
        let finder = SlowFiles(), model = makeModel(links: QuickLink.standard, finder: finder)
        model.fileWait = .seconds(600)
        model.query = "weather lisbon"
        model.run(model.selected!, paster: paster)
        model.closed()
        await finder.finish([])
        try await Task.sleep(for: .milliseconds(200))
        #expect(visited.isEmpty)
    }

    @Test func linksTakeAQuery() throws {
        let model = makeModel(links: QuickLink.standard)
        model.query = "yt lo-fi & jazz"
        #expect(model.selected?.title == "Search YouTube for “lo-fi & jazz”")
        model.run(model.selected!, paster: paster)
        model.query = "gh"
        model.run(model.selected!, paster: paster)
        #expect(visited == ["https://www.youtube.com/results?search_query=lo-fi%20%26%20jazz", "https://github.com/"])
        model.query = "nothing like this"
        #expect(model.items.map(\.title) == ["Search Google for “nothing like this”"])
        model.run(model.selected!, secondary: true, paster: paster)
        #expect(copied == ["https://www.google.com/search?q=nothing%20like%20this"])
        let saved = try #require(JSONFile<QuickUsage>(url: folder.appending(path: "search-usage.json")).load())
        #expect(saved.picks.isEmpty && saved.entries.count == 2)
        model.query = "12*3"
        #expect(model.sections.map(\.title) == ["Answer"])
        model.options.setShown(.links, false)
        model.query = "nothing like this"
        #expect(model.items.isEmpty)
    }

    @Test func linksSurviveARelaunch() {
        let model = makeModel(links: QuickLink.standard)
        var link = QuickLink(name: "Wiki", keyword: "wiki", address: "https://wiki.example.com/?q={query}")
        model.save(link)
        link.name = "Team wiki"
        model.save(link)
        #expect(JSONFile<[QuickLink]>(url: folder.appending(path: "links.json")).load() == QuickLink.standard + [link])
    }

    @Test func pastesEmojiAndRemembersThem() throws {
        preferences.values.pastesDirectly = false
        let finder = StubFiles([FileEntry(path: "/Files/Heart.txt")])
        let model = makeModel(links: QuickLink.standard, finder: finder)
        model.save(Snippet(name: "Hearts", keyword: ":hearts", text: "x"))
        model.query = ":heart"
        #expect(model.sections.map(\.title) == ["Emoji and symbols", "Snippets"] && model.selected?.title == "Red heart")
        let blue = try #require(model.items.first { $0.title == "Blue heart" })
        model.run(blue, secondary: true, paster: paster)
        #expect(copied == ["💙"])
        model.query = ":"
        #expect(model.selected?.id == blue.id)
        model.options.showsRecent = false
        #expect(model.selected?.title == "Thumbs up sign")
        model.query = ":zzqx"
        #expect(model.items.isEmpty && model.emptyReason.title == "No emoji or symbol with that name")
        model.options.showsRecent = true
        model.query = ""
        #expect(!model.items.contains { $0.id == blue.id })
    }

    @Test func actionsRunOnlyWhenTheirComponentCan() {
        let model = makeModel()
        model.query = "timer 10"
        #expect(!model.items.contains { $0.id == "action" })
        model.act = { [unowned self] in actions.append($0) }
        #expect(model.selected?.title == "Start a timer for 10 minutes")
        model.run(model.selected!, paster: paster)
        #expect(actions == [.timer(600)] && !model.hasUsage)
        (preferences.values.pages, preferences.values.pinned, preferences.values.compactOrder) = ([], [], [])
        model.query = "timer 20"
        #expect(!model.items.contains { $0.id == "action" })
    }

    @Test func locksOrSaysWhyNot() {
        #expect(ScreenLock.isAvailable)
        let model = makeModel()
        model.query = "lock"
        model.run(model.selected!, paster: paster)
        #expect(locks == 1 && dismissals == 1 && commands.isEmpty)
        installed = false
        model.run(model.selected!, paster: paster)
        #expect(dismissals == 1 && model.failure != nil)
    }

    @Test func selectionWrapsAndEscapeClearsFirst() {
        let model = makeModel()
        model.query = "s"
        let first = model.selectedID
        model.move(.up)
        #expect(model.selectedID == model.items.last?.id)
        model.move(.down)
        #expect(model.selectedID == first)
        #expect(model.escape())
        #expect(model.query.isEmpty && !model.items.isEmpty)
        #expect(!model.escape())
    }

    @Test func snippetsSurviveARelaunch() {
        let model = makeModel()
        var snippet = Snippet(name: "Greeting", keyword: ";hi", text: "Hello {clipboard}")
        model.save(snippet)
        snippet.text = "Hi {clipboard}"
        model.save(snippet)
        let file = JSONFile<[Snippet]>(url: folder.appending(path: "snippets.json"))
        #expect(file.load() == [snippet])
        model.query = ";hi"
        #expect(model.selected?.title == "Greeting")
        model.run(model.selected!, secondary: true, paster: paster)
        #expect(copied == ["Hi copied"])
        model.delete(snippet)
        #expect(file.load() == [])
    }

    @Test func setsAnUnreadableFileAside() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "snippets.json")
        try Data("nope".utf8).write(to: url)
        #expect(JSONFile<[Snippet]>(url: url).load() == nil)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.count == 1 && names[0].hasPrefix("snippets.unreadable-"))
    }

    @Test func placeholdersFillOnceAndOnlyReadTheClipboardWhenUsed() {
        let date = Date(timeIntervalSince1970: 0), zone = TimeZone(identifier: "UTC")!
        func expand(_ text: String, _ clipboard: @escaping () -> String?) -> String {
            Snippet(name: "", text: text).expanded(from: .init(date: date, locale: Locale(identifier: "en_GB"), zone: zone) { _ in clipboard() }).text
        }
        #expect(expand("{clipboard} {x} {", { "{date}" }) == "{date} {x} {")
        #expect(expand("{date} at {time}", { Issue.record("read"); return nil }) == "1 January 1970 at 0:00")
    }

    @Test func demoTouchesNothing() {
        let model = makeModel(links: QuickLink.standard)
        model.loadDemo()
        model.save(Snippet(name: "x", text: "y"))
        for query in ["", "budget", "timer 10", "g cats", "20 usd in eur", "password 20"] {
            model.query = query
            model.items.forEach { model.run($0, paster: paster) }
        }
        #expect(visited.isEmpty && actions.isEmpty && opened.isEmpty && copied.isEmpty && commands.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func typingStaysFast() {
        let model = makeModel(apps: (0..<600).map { "Some Vendor Application \($0) Pro" })
        let queries = ["s", "sv", "app", "vendor pro", "smvnd", "left", "5 km in mi", "12*3", ":he", ":arrow"]
        // Processor time, so other work on the machine does not count.
        let before = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        queries.forEach { model.query = $0 }
        let elapsed = Duration.nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - before)
        // A debug build of a heavy case, far under one frame each in release.
        #expect(elapsed / queries.count < .milliseconds(60))
    }

    @Test func findsAppsInFoldersOnce() throws {
        let nested = folder.appending(path: "Vendor/Tool.app/Contents/Inner.app")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let apps = AppIndex.scan(folders: [folder.path, folder.path, "/missing"], extras: [])
        #expect(apps.map(\.name) == ["Tool"] && apps[0].folder == "Vendor")
    }

    @Test func fieldKeysReachSearch() throws {
        // The field asks it for the current event.
        _ = NSApplication.shared
        var keys: [QuickKey] = [], text = ""
        let coordinator = QuickSearchField(text: .init { text } set: { text = $0 }, placeholder: "") { keys.append($0) }.makeCoordinator()
        let field = NSTextField(), editor = NSTextView()
        for selector in [#selector(NSResponder.moveUp(_:)), #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertNewline(_:))] {
            #expect(coordinator.control(field, textView: editor, doCommandBy: selector))
        }
        #expect(!coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.deleteBackward(_:))))
        editor.string = "a"
        #expect(!coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveLeft(_:))), "The caret moves in the text")
        #expect(keys == [.move(.up), .move(.down), .run])

        func press(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) throws -> QuickKey? {
            QuickSearchField.Field.key(for: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                                                          characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)))
        }
        #expect(try press(36, "\r", .command) == .second)
        #expect(try press(20, "3", .command) == .number(3))
        #expect(try press(16, "y", .command) == .look && press(8, "c", [.command, .option]) == .copyPath && press(8, "c", .command) == nil)
        #expect(try press(20, "3", [.command, .shift]) == nil)
        #expect(try press(9, "v", .command) == nil)
    }
}
