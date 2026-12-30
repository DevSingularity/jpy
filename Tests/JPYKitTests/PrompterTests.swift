import Foundation
import Testing
@testable import JPYKit

@Suite struct PrompterTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func layout(_ words: [Int]) -> ScriptLayout {
        ScriptLayout(lines: words.enumerated().map { .init(text: "line \($0.offset)", words: $0.element, top: Double($0.offset)) })
    }

    // MARK: Position

    @Test func speedIsWordsPerMinute() {
        let script = layout([6, 6, 6, 2])
        // 20 words at 120 a minute take ten seconds.
        #expect(script.rate(wordsPerMinute: 120) * 10 == script.length)
        #expect(layout([]).rate(wordsPerMinute: 120) == 0)
    }

    @Test func positionDependsOnlyOnTime() {
        var play = Playback()
        play.length = 100
        play.setRate(2, at: t0)
        play.play(at: t0)
        #expect(play.position(at: t0 + 3) == 6)
        play.pause(at: t0 + 3)
        #expect(play.position(at: t0 + 500) == 6)
        play.play(at: t0 + 500)
        #expect(play.position(at: t0 + 501) == 8)
        #expect(play.position(at: t0 + 5000) == 100)
        #expect(play.timeLeft(at: t0 + 501) == 46)
    }

    @Test func changingSpeedKeepsThePlace() {
        var play = Playback()
        play.length = 100
        play.setRate(1, at: t0)
        play.play(at: t0)
        play.setRate(3, at: t0 + 10)
        #expect(play.position(at: t0 + 10) == 10)
        #expect(play.position(at: t0 + 12) == 16)
        play.move(to: -5, at: t0 + 12)
        #expect(play.position(at: t0 + 13) == 3)
    }

    @Test func placeSurvivesNewLineBreaks() {
        let wide = layout([8, 8, 8]), narrow = layout([4, 4, 4, 4, 4, 4])
        #expect(wide.word(at: 1.5) == 12)
        #expect(narrow.position(ofWord: wide.word(at: 1.5)) == 3)
        #expect(narrow.position(ofWord: 24) == narrow.length)
    }

    @Test func wrapsWithoutLosingWords() {
        let text = "One two three four five six seven eight nine ten.\n\n  Second paragraph here.  "
        let script = ScriptLayout.make(text, width: 150, fontSize: 28)
        #expect(script.words == 13)
        #expect(script.lines.count > 3)
        #expect(script.lines.map(\.text).joined(separator: " ") == "One two three four five six seven eight nine ten. Second paragraph here.")
        let second = script.lines.firstIndex { $0.text.hasPrefix("Second") }!
        #expect(script.lines[second].top == script.lines[second - 1].top + 1 + ScriptLayout.paragraphGap)
        #expect(script.index(at: script.lines[second].top - 0.2) == second - 1)
        #expect(ScriptLayout.make(" \n\n ", width: 150, fontSize: 28).lines.isEmpty)
    }

    @Test func countsWordsWithoutSpaces() { #expect(ScriptText.words(in: "今日はとても良い天気です").count > 3) }

    @Test func theLineBeingReadIsBrightest() {
        #expect(ScriptReader.brightness(0.5) == 1)
        #expect(ScriptReader.brightness(1) < 0.7)
        #expect(ScriptReader.brightness(-1) < ScriptReader.brightness(1), "What comes next matters more than what is over.")
        #expect(ScriptReader.brightness(3) < ScriptReader.brightness(2))
    }

    @Test(arguments: PrompterOptions.TextSize.allCases, PrompterOptions.LineSpacing.allCases)
    func theNextLineAlwaysShows(_ size: PrompterOptions.TextSize, _ spacing: PrompterOptions.LineSpacing) {
        for isFull in [true, false] {
            let line = (size.points(isFull: isFull) * spacing.factor).rounded(), place = ReadingPlace(lineHeight: line)
            #expect(place.focusY + line * 1.5 <= ReadingPlace.height + 4)
            // The first line starts whole, and so does the one above the focus line when there is room for it.
            #expect(place.focusY - place.firstScroll * line == ReadingPlace.top)
            let last = place.focusY - line * 1.5
            #expect(last >= 0 || last + line <= ReadingPlace.top)
        }
    }

    @MainActor @Test func theCountShowsWhileThePointerRestsOnPlay() {
        let model = model(script, beat: .seconds(5))
        model.point(true)
        model.toggle(holding: NotchState())
        #expect(model.phase == .counting(3) && !model.showsControls)
        model.stop()
    }

    // MARK: Running

    @MainActor private func model(_ text: String = "", folder: URL? = nil, beat: Duration = .milliseconds(20)) -> PrompterModel {
        let model = PrompterModel(preferences: Preferences(defaults: nil), directory: folder ?? temporaryFolder(), defaults: nil, beat: beat)
        model.start()
        if !text.isEmpty { model.text = text }
        return model
    }

    private func temporaryFolder() -> URL { FileManager.default.temporaryDirectory.appending(path: "jpy-prompter-\(UUID().uuidString)") }

    private let script = Array(repeating: "word", count: 400).joined(separator: " ")

    @MainActor @Test func escapeGoesOneStepBack() {
        let model = model(script)
        model.pane = .editing
        model.setVisible(false)
        #expect(!model.escape(), "Nothing on a hidden tile takes the key.")
        model.setVisible(true)
        defer { model.setVisible(false); model.stop() }
        for pane in [PrompterModel.Pane.editing, .pace] {
            model.pane = pane
            #expect(model.escape() && model.pane == .reading)
        }
        #expect(!model.escape())
    }

    @MainActor @Test func countsDownThenPlaysAndHoldsOnce() async throws {
        let model = model(script), state = NotchState()
        model.toggle(holding: state)
        #expect(model.phase == .counting(3))
        #expect(state.holds == 1)
        try await eventually("The count ends") { model.phase == .playing }
        #expect(state.holds == 1)
        try await eventually("The text moves") { model.position(at: Date()) > 0 }
        model.toggle(holding: state)
        #expect(model.phase == .paused)
        #expect(state.holds == 0)
        // Resuming mid-script does not count again.
        #expect(model.playback.position > 0)
        model.toggle(holding: state)
        #expect(model.phase == .playing)
        model.stop()
        model.stop()
        #expect(state.holds == 0)
    }

    @MainActor @Test func countCanBeSkippedOrCancelled() async throws {
        let model = model(script, beat: .milliseconds(50)), other = self.model(script, beat: .milliseconds(50)), state = NotchState()
        model.toggle(holding: state)
        model.toggle(holding: state)
        #expect(model.phase == .playing)
        model.retake()
        model.toggle(holding: state)
        model.pause()
        // A count that started later has ended, so the cancelled one would have too.
        other.toggle(holding: NotchState())
        try await eventually("The other count ends") { other.phase == .playing }
        other.stop()
        #expect(model.phase == .paused)
        #expect(state.holds == 0)
    }

    @MainActor @Test func reachingTheEndLetsGo() async throws {
        let model = model(script), state = NotchState()
        model.move(by: model.layout.length - 0.02)
        model.toggle(holding: state)
        #expect(state.holds == 1)
        try await eventually("It stops at the end") { model.phase == .paused }
        #expect(model.isAtEnd)
        #expect(state.holds == 0)
    }

    @MainActor @Test func editingAndLeavingPause() {
        let model = model(script, beat: .seconds(5)), state = NotchState()
        model.toggle(holding: state)
        model.isEditing = true
        #expect(state.holds == 0)
        model.toggle(holding: state)
        #expect(model.phase == .paused)
        model.isEditing = false
        model.toggle(holding: state)
        model.setVisible(false)
        #expect(state.holds == 0)
    }

    @MainActor @Test func speedStaysInRange() {
        let model = model(script)
        for _ in 0..<50 { model.changeSpeed(by: Pace.step) }
        #expect(model.speed == Pace.speeds.upperBound)
        #expect(abs(model.timeLeft(at: Date()) - 400 / 300 * 60) < 0.001)
    }

    @MainActor @Test func pointingPausesAndLeavingCarriesOn() {
        let model = model(script), state = NotchState()
        model.toggle(holding: state)
        model.point(true)
        model.toggle(holding: state)
        // The pointer was already there when Play was pressed.
        #expect(model.phase == .playing && !model.showsControls)
        model.point(false)
        model.point(true)
        #expect(model.phase == .peeking && model.showsControls && state.holds == 1)
        model.point(false)
        #expect(model.phase == .playing && !model.showsControls)
        model.point(true)
        model.pause()
        model.point(false)
        #expect(model.phase == .paused && state.holds == 0)
    }

    @MainActor @Test func pointingOnlyShowsTheControlsWhenPausingIsOff() {
        let preferences = Preferences(defaults: nil)
        preferences.values.prompterOptions.pausesOnHover = false
        preferences.values.prompterOptions.countdown = 0
        let model = PrompterModel(preferences: preferences, directory: temporaryFolder(), defaults: nil)
        model.start()
        model.text = script
        model.toggle(holding: NotchState())
        #expect(model.phase == .playing)
        model.point(true)
        #expect(model.phase == .playing && model.showsControls)
        model.stop()
    }

    // MARK: Saving

    @MainActor @Test func unreadableScriptIsNeverOverwritten() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "script.txt"), bytes = Data([0xFF, 0xFE, 0xC3, 0x28])
        try bytes.write(to: file)
        let model = model(folder: folder)
        #expect(model.archive.loadFailure != nil)
        model.text = "Something else"
        model.stop()
        #expect(try Data(contentsOf: file) == bytes)
        try Data("Fixed".utf8).write(to: file)
        model.archive.load()
        #expect(model.archive.loadFailure == nil && model.archive.library.scripts.map(\.text) == ["Fixed", "Something else"])
        model.stop()
    }

    @MainActor @Test func demoWritesNothingAndHoldsNothing() {
        let folder = temporaryFolder(), state = NotchState()
        let model = PrompterModel(preferences: Preferences(defaults: nil), directory: folder, defaults: nil)
        model.loadDemo()
        model.text += " More."
        model.toggle(holding: state)
        model.archive.flush()
        #expect(state.holds == 0)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
