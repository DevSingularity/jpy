import Foundation
import Testing
@testable import JPYKit

/// What happens around a take: parts, going back, the place that is kept, and how it went.
@MainActor @Suite struct PrompterTakeTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private static let talk = """
    # Welcome
    One two three four five six seven eight nine ten.
    # The idea
    Red orange yellow green blue indigo violet.
    [pause]
    Black white grey brown.
    # Demo
    North south east west.
    """

    private func layout(_ text: String) -> ScriptLayout { ScriptLayout.make(text, width: 480, fontSize: 28) }

    private func model(_ text: String = talk, folder: URL? = nil, _ change: (inout PrompterOptions) -> Void = { $0.countdown = 0 }) -> PrompterModel {
        let preferences = Preferences(defaults: nil)
        change(&preferences.values.prompterOptions)
        let model = PrompterModel(preferences: preferences, directory: folder ?? temporaryFolder(), defaults: nil, beat: .seconds(5))
        model.start()
        if !text.isEmpty { model.text = text }
        return model
    }

    private func temporaryFolder() -> URL { FileManager.default.temporaryDirectory.appending(path: "jpy-take-\(UUID().uuidString)") }
    private func word(_ model: PrompterModel) -> Int { model.currentWord(at: model.playback.position) }

    // MARK: Parts

    @Test func headingsNamePartsAndAreNotRead() {
        let layout = layout(Self.talk)
        #expect(layout.parts == [.init(title: "Welcome", word: 0), .init(title: "The idea", word: 10), .init(title: "Demo", word: 21)])
        #expect(layout.words == 25 && ScriptText.words(in: Self.talk).count == 25)
        #expect(layout.lines.first?.text == "Welcome" && layout.lines.first?.isHeading == true)
        #expect(ScriptText.heading("#hashtag") == nil && ScriptText.heading("# ") == nil && ScriptText.heading("### A # b ") == "A # b")
        #expect(PrompterScript(text: "# Launch talk\nHello").name == "Launch talk")
    }

    @Test func withoutHeadingsEveryParagraphIsAPart() {
        #expect(layout("One two.\n\n[pause]\nThree four.\nFive.").parts == [.init(word: 0), .init(word: 2), .init(word: 4)])
        #expect(layout("Hello all.\n# Next\nMore.\n# Empty").parts.map(\.title) == ["Start", "Next"])
        #expect(layout("").parts.isEmpty && layout("# Only a heading").parts.isEmpty)
    }

    @Test func readingAgainGoesPartByPart() {
        let model = model()
        model.go(to: 15)
        model.retake()
        #expect(word(model) == 10 && model.phase == .paused)
        model.retake()
        #expect(word(model) == 0)
        model.retake()
        #expect(word(model) == 0 && model.playback.position == 0)
        model.go(to: 24)
        model.move(by: 50)
        #expect(model.isAtEnd)
        model.retake()
        #expect(word(model) == 21, "From the end it is the last part that is read again.")
    }

    @Test func aPartReadAgainCountsDown() {
        let model = model { $0.countdown = 3 }, state = NotchState()
        defer { model.stop() }
        model.go(to: 15)
        model.retake()
        model.toggle(holding: state)
        #expect(model.phase == .counting(3))
    }

    @Test func theClickerStartsThenJumps() {
        let model = model(), state = NotchState()
        defer { model.stop() }
        model.next(holding: state)
        #expect(model.phase == .playing && word(model) == 0)
        model.next(holding: state)
        #expect(model.phase == .playing && word(model) == 10)
        model.next(holding: state)
        model.next(holding: state)
        #expect(word(model) == 21, "The last part has nothing after it.")
        model.back()
        #expect(model.phase == .playing && word(model) == 10, "It had only just begun.")
        model.move(by: 100)
        model.pause()
        model.next(holding: state)
        #expect(model.phase == .paused && model.isAtEnd, "One press too many does not start over.")
    }

    @Test func stopsAtTheNextPartAndWaits() async throws {
        let model = model { $0.stopsAfterParts = true; $0.countdown = 3 }, state = NotchState()
        defer { model.stop() }
        model.setVisible(true)
        model.setSpeed(300)
        model.go(to: 9)
        model.toggle(holding: state)
        model.toggle(holding: state)
        #expect(model.phase == .playing)
        try await eventually("stops at the second part") { model.phase == .paused }
        #expect(word(model) == 10 && model.isBetweenParts && state.holds == 1 && model.finished == nil)
        model.retake()
        #expect(word(model) == 0 && state.holds == 1, "The part just read, once more.")
        model.go(to: 10)
        model.next(holding: state)
        #expect(model.phase == .counting(3) && word(model) == 10, "The next take counts down.")
        model.toggle(holding: state)
        #expect(model.phase == .playing && !model.isBetweenParts)
        model.next(holding: state)
        #expect(word(model) == 21)
        model.pause()
        #expect(state.holds == 0)
        model.go(to: model.layout.words - 1)
        model.toggle(holding: state)
        model.toggle(holding: state)
        try await eventually("the last part ends the script") { model.isAtEnd }
        #expect(model.phase == .paused && !model.isBetweenParts && state.holds == 0)
    }

    @Test func leavingWhileItWaitsLetsGo() async throws {
        let model = model { $0.stopsAfterParts = true; $0.countdown = 0 }, state = NotchState()
        defer { model.stop() }
        model.setVisible(true)
        model.setSpeed(300)
        model.go(to: 9)
        model.toggle(holding: state)
        try await eventually("waits") { model.isBetweenParts }
        model.setVisible(false)
        #expect(state.holds == 0 && !model.isBetweenParts)
    }

    @Test func theClickerKeysAreTakenOnlyForAScriptOnScreen() {
        let model = model { $0.usesClicker = true }
        #expect(!model.wantsClicker)
        model.setVisible(true)
        #expect(model.wantsClicker)
        model.pane = .editing
        #expect(!model.wantsClicker)
        model.pane = .reading
        model.setVisible(false)
        #expect(!model.wantsClicker && !PrompterOptions().usesClicker)
    }

    // MARK: The place

    @Test func thePlaceSurvivesQuittingAndSwitching() {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = model(folder: folder)
        first.go(to: 13)
        first.setVisible(false)
        first.stop()
        let second = model("", folder: folder)
        #expect(word(second) == 13)
        let id = second.script.id
        second.add(PrompterScript(text: "Another script to read."))
        #expect(word(second) == 0)
        second.select(id)
        #expect(word(second) == 13)
        second.move(by: 100)
        second.stop()
        #expect(second.script.place == nil, "A script read to the end starts from the top.")
    }

    @Test func scriptsSavedBeforeHaveNoPlace() throws {
        let old = #"{"id":"\#(UUID().uuidString)","title":"A","text":"Hello"}"#
        #expect(try JSONDecoder().decode(PrompterScript.self, from: Data(old.utf8)).place == nil)
    }

    // MARK: How it went

    @Test func aTakeCountsOnlyTheFinalCut() {
        var take = Take(from: 0)
        take.play(from: 0, at: t0)
        take.pause(at: 100, t0 + 50)
        take.pause(at: 0, t0 + 90)
        #expect(take.seconds == 50 && take.speed(upTo: 100) == 120)
        // Twenty words are read again.
        take.skipped = [10..<20, 85..<95]
        take.play(from: 80, at: t0 + 100)
        #expect(take.seconds == 40 && take.skipped == [10..<20])
        take.pause(at: 120, t0 + 120)
        #expect(take.seconds == 60 && take.speed(upTo: 120) == 110)
        // Jumped over on purpose, so neither read nor skipped.
        take.play(from: 150, at: t0 + 200)
        take.pause(at: 160, t0 + 205)
        #expect(take.speed(upTo: 160) == Pace.speed(words: 120, seconds: 65) && take.skipped == [10..<20])
        take.play(from: 0, at: t0 + 300)
        #expect(take == { var new = Take(from: 0); new.play(from: 0, at: t0 + 300); return new }())
    }

    @Test func comparesWithTheTarget() {
        #expect(Take.compared(98, to: 90) == "8 seconds over 1:30")
        #expect(Take.compared(20, to: 90) == "1:10 under 1:30")
        #expect(Take.compared(91, to: 90) == "Right on 1:30" && Take.compared(91, to: nil) == nil)
    }

    @Test func theEndSaysHowItWentUntilTheScriptMoves() {
        let model = PrompterModel(preferences: Preferences(defaults: nil), directory: temporaryFolder(), defaults: nil)
        model.loadDemo()
        #expect(model.finished == nil)
        model.showDemoTake()
        #expect(model.finished?.seconds == 38)
        let first = model.take!.skipped[0].lowerBound
        model.showSkipped()
        #expect(model.finished == nil && model.take?.isSkipped(first) == true)
        #expect(model.layout.lines[model.layout.index(at: model.playback.position)].firstWord <= first)
    }

    @Test func leftOutWordsAreFoundAndMisheardOnesAreNot() {
        let text = """
        Thanks for joining the launch today. The team worked on this project for eleven months.
        Every morning we look at the top of the screen, and nothing ever happens there.
        So we asked one simple question about the camera housing. What could live beside it?
        """
        let words = ScriptText.words(in: text)
        func read(_ spoken: String) -> VoiceFollower {
            var follower = VoiceFollower(words: words, locale: Locale(identifier: "en-US")), heard: [String] = []
            for word in ScriptText.words(in: spoken) {
                heard.append(word)
                follower.hear(Heard(stretch: 0, words: heard))
            }
            return follower
        }
        #expect(read(text).skipped.isEmpty)
        #expect(read(text.replacing("eleven", with: "seven").replacing("morning", with: "evening")).skipped.isEmpty)
        let line = words.firstIndex { $0.hasPrefix("Every") }!, next = words.firstIndex { $0.hasPrefix("So") }!
        let left = read("Thanks for joining the launch today. The team worked on this project for eleven months. So we asked one simple question about the camera housing. What could live beside it?")
        #expect(left.skipped == [line..<next] && left.isAtEnd)
        let again = read("Thanks for joining the launch today. So we asked one simple question. Thanks for joining the launch today. The team worked on this project")
        #expect(again.skipped.isEmpty, "Read after all.")
    }

    // MARK: Slides

    private static let relations = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static func links(_ list: [(String, String, String)]) -> String {
        "<Relationships xmlns=\"x\">" + list.map { "<Relationship Id=\"\($0.0)\" Type=\"\(relations)/\($0.1)\" Target=\"\($0.2)\"/>" }.joined() + "</Relationships>"
    }
    private static func shapes(_ list: [(String, [String])]) -> String {
        "<p:sld xmlns:p=\"p\" xmlns:a=\"a\">" + list.map { kind, lines in
            "<p:sp><p:nvPr><p:ph type=\"\(kind)\"/></p:nvPr><p:txBody>" + lines.map { "<a:p><a:r><a:t>\($0)</a:t></a:r></a:p>" }.joined() + "</p:txBody></p:sp>"
        }.joined() + "</p:sld>"
    }
    /// Shown in the order of the deck, which is not the order of the file names.
    private static let deck: [String: String] = [
        "ppt/presentation.xml": "<p:presentation xmlns:p=\"p\" xmlns:r=\"r\"><p:sldIdLst><p:sldId id=\"256\" r:id=\"rId7\"/><p:sldId id=\"257\" r:id=\"rId3\"/><p:sldId id=\"258\" r:id=\"rId4\"/></p:sldIdLst></p:presentation>",
        "ppt/_rels/presentation.xml.rels": links([("rId3", "slide", "slides/slide1.xml"), ("rId4", "slide", "slides/slide3.xml"), ("rId7", "slide", "slides/slide2.xml")]),
        "ppt/slides/slide1.xml": shapes([("body", ["Bullet"])]),
        "ppt/slides/slide2.xml": shapes([("ctrTitle", ["Our &amp; plan"])]),
        "ppt/slides/slide3.xml": shapes([("title", ["No notes"])]),
        "ppt/slides/_rels/slide1.xml.rels": links([("rId1", "notesSlide", "../notesSlides/notesSlide1.xml")]),
        "ppt/slides/_rels/slide2.xml.rels": links([("rId1", "notesSlide", "../notesSlides/notesSlide2.xml")]),
        "ppt/notesSlides/notesSlide1.xml": shapes([("body", ["Second."]), ("sldNum", ["1"])]),
        "ppt/notesSlides/notesSlide2.xml": shapes([("body", ["Say hello.", "", "Then smile."]), ("sldNum", ["2"])]),
    ]

    @Test func everySlideWithNotesBecomesAPart() throws {
        let script = try SlideNotes.script { Self.deck[$0].map { Data($0.utf8) } }
        #expect(script == "# Our & plan\nSay hello.\nThen smile.\n\n# Slide 2\nSecond.")
        #expect(layout(script).parts.map(\.title) == ["Our & plan", "Slide 2"])
        #expect(throws: SlideNotes.Failure.noNotes) { try SlideNotes.script { $0.contains("notes") ? nil : Self.deck[$0].map { Data($0.utf8) } } }
        #expect(throws: SlideNotes.Failure.damaged) { try SlideNotes.script { _ in nil } }
    }

    @Test func readsARealPresentationFile() throws {
        let folder = temporaryFolder(), parts = folder.appending(path: "parts"), file = folder.appending(path: "Talk [final] *1.pptx")
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, text) in Self.deck {
            let url = parts.appending(path: name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", parts.path, file.path]
        try ditto.run()
        ditto.waitUntilExit()
        let script = try ScriptImport.script(from: file)
        #expect(script.title == "Talk [final] *1" && script.text.hasPrefix("# Our & plan\nSay hello."))
        try Data("not a zip".utf8).write(to: file)
        #expect(throws: SlideNotes.Failure.damaged) { try ScriptImport.script(from: file) }
    }

    @Test func readsWordFiles() throws {
        let text = NSAttributedString(string: "Hello all.\nGoodbye.")
        let data = try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
        #expect(try ScriptImport.text(from: data, type: "docx") == "Hello all.\nGoodbye.")
    }
}
