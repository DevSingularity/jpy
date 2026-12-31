import Foundation
import Testing
@testable import JPYKit

@Suite struct PrompterFollowTests {
    private static let talk = """
    Thanks for joining the launch today. The team worked on this project for eleven months.
    Every morning we look at the top of the screen, and nothing ever happens there.
    So we asked one simple question about the camera housing. What could live beside it?
    The answer surprised everybody in the building, including our own designers.
    """
    private let talk = ScriptText.words(in: talk)
    private let english = Locale(identifier: "en-US")

    private func follower(_ text: String = talk) -> VoiceFollower { VoiceFollower(words: ScriptText.words(in: text), locale: english) }

    /// Speaks one word at a time, the way partial results grow.
    @discardableResult
    private func say(_ text: String, to follower: inout VoiceFollower, stretch: Int = 0, after spoken: String = "") -> [Int] {
        var heard = ScriptText.words(in: spoken)
        return ScriptText.words(in: text).map {
            heard.append($0)
            follower.hear(Heard(stretch: stretch, words: heard))
            return follower.word
        }
    }

    private func index(of phrase: String) -> Int {
        let words = ScriptText.words(in: phrase)
        return talk.indices.first { talk[$0...].prefix(words.count).elementsEqual(words, by: { $0.hasPrefix($1.trimmingCharacters(in: .whitespaces)) }) }!
    }

    @Test func followsEachWord() {
        var follower = follower()
        #expect(say(Self.talk, to: &follower) == Array(1...talk.count))
        #expect(follower.isAtEnd)
    }

    @Test func waitsWhileNothingNewIsHeard() {
        var follower = follower()
        say("thanks for joining", to: &follower)
        for _ in 0..<20 { follower.hear(Heard(stretch: 0, words: ["thanks", "for", "joining"])) }
        #expect(follower.word == 3)
        follower.hear(Heard(stretch: 1, words: []))
        #expect(follower.word == 3)
        say("the launch", to: &follower, stretch: 2)
        #expect(follower.word == 5)
    }

    @Test func catchesUpAfterASkippedLine() {
        var follower = follower()
        say("Thanks for joining the launch today", to: &follower)
        let line = index(of: "Every morning")
        let places = say("every morning we look at", to: &follower, stretch: 1)
        #expect(places.last == line + 5)
        #expect(places.firstIndex(of: line + 4).map { $0 <= 3 } == true)
    }

    @Test func goesBackWhenALineIsReadAgain() {
        var follower = follower()
        say("Thanks for joining the launch today The team worked on this project for eleven months", to: &follower)
        say("the team worked on this project", to: &follower, stretch: 1)
        #expect(follower.word == 12)
    }

    @Test func survivesMisheardWords() {
        var follower = follower()
        say("thanks four joining the lunch today the teem worked on this project", to: &follower)
        #expect(follower.word == 12)
    }

    @Test func holdsThePlaceDuringImprovisation() {
        var follower = follower()
        say("thanks for joining the launch today", to: &follower)
        let places = say("oh and by the way it is so nice to see all of you in the room and we have some coffee at the back for later", to: &follower, stretch: 1)
        #expect(places.allSatisfy { (6...8).contains($0) }, "\(places)")
        say("the team worked on this project", to: &follower, stretch: 2)
        #expect(follower.word == 12)
    }

    @Test(arguments: ["the", "we", "at", "of", "designers", "building"]) func neverJumpsOnOneWord(_ word: String) {
        var follower = follower()
        say("thanks for joining", to: &follower)
        say(word, to: &follower, stretch: 1)
        #expect(follower.word <= 4)
    }

    @Test func farCommonPhraseIsNotEnough() {
        let filler = (0..<150).map { "filler\($0) " }.joined()
        var follower = follower("We begin right here and carry on. " + filler + " and so we can see that it is on")
        say("we begin right here", to: &follower)
        let places = say("so we can see that", to: &follower, stretch: 1)
        #expect(places.allSatisfy { $0 <= 6 })
    }

    @Test func repeatedPhraseTakesTheNextOne() {
        var follower = follower("We are fast. We are simple. We are free. We are fast. We are done here.")
        #expect(say("we are fast we are simple we are free we are fast we are done", to: &follower) == Array(1...15))
    }

    @Test func sameWordOverAndOver() {
        var follower = follower(Array(repeating: "no", count: 60).joined(separator: " "))
        #expect(say(Array(repeating: "no", count: 40).joined(separator: " "), to: &follower).last == 40)
    }

    @Test func correctedGuessesAreTakenBack() {
        var follower = follower()
        for guess in ["think", "thanks", "thanks for", "thanks for join", "thanks for joining", "thanks for joining a", "thanks for joining the", "thanks for joining the launch"] {
            follower.hear(Heard(stretch: 0, words: guess.split(separator: " ").map(String.init)))
        }
        #expect(follower.word == 5)
        // The whole sentence comes back once more as final.
        follower.hear(Heard(stretch: 0, words: ["Thanks", "for", "joining", "the", "launch"]))
        #expect(follower.word == 5)
    }

    @Test func recognizerThatStartsOverInTheSameStretch() {
        var follower = follower()
        say("Thanks for joining the launch today", to: &follower)
        say("the team worked", to: &follower)
        #expect(follower.word == 9)
    }

    @Test func lateResultsOfAnOldStretchAreIgnored() {
        var follower = follower()
        say("thanks for joining the launch", to: &follower, stretch: 1)
        follower.hear(Heard(stretch: 0, words: ["thanks"]))
        #expect(follower.word == 5)
    }

    @Test func movingByHandStartsFresh() {
        var follower = follower()
        say("thanks for joining the launch", to: &follower)
        let line = index(of: "So we asked")
        follower.move(to: line)
        #expect(follower.word == line)
        say("so we asked", to: &follower, after: "thanks for joining the launch")
        #expect(follower.word == line + 3)
        follower.move(to: 999)
        #expect(follower.isAtEnd)
    }

    @Test func numbersMatchHoweverTheyAreWritten() {
        var digits = follower("We sold 25 boats in 2024 to 3 people.")
        #expect(say("we sold twenty five boats in 2024 to three people", to: &digits).last == 9)
        var spelled = follower("We sold twenty-five boats today.")
        #expect(say("we sold 25 boats today", to: &spelled).last == spelled.wordCount)
    }

    @Test func otherLanguages() {
        var spanish = VoiceFollower(words: ScriptText.words(in: "¿Cómo estás? Mañana presentaré el informe número 7."), locale: Locale(identifier: "es-ES"))
        #expect(say("como estas manana presentare el informe numero siete", to: &spanish).last == 8)
        var japanese = VoiceFollower(words: ScriptText.words(in: "今日はとても良い天気です。明日は雨が降るでしょう。"), locale: Locale(identifier: "ja-JP"))
        say("今日はとても良い天気です", to: &japanese)
        #expect(japanese.word > 3 && !japanese.isAtEnd)
        say("明日は雨が降るでしょう", to: &japanese, stretch: 1)
        #expect(japanese.isAtEnd)
    }

    @Test func emptyScriptIsHarmless() {
        var follower = follower("")
        say("hello there", to: &follower)
        #expect(follower.word == 0 && follower.isAtEnd)
    }

    @Test func longScriptsStayQuick() {
        let text = (0..<8000).map { "word\($0 % 900)" }.joined(separator: " ")
        var follower = follower(text)
        let words = ScriptText.words(in: text)
        for count in 1...60 { follower.hear(Heard(stretch: 0, words: Array(words.prefix(count)))) }
        #expect(follower.word == 60)
    }

    // MARK: Sessions

    @Test func requestsAreRenewedBetweenSentences() {
        #expect(!SessionPolicy.shouldRenew(age: 30, sinceLastWord: 10))
        #expect(!SessionPolicy.shouldRenew(age: 45, sinceLastWord: 0.2))
        #expect(SessionPolicy.shouldRenew(age: 45, sinceLastWord: 1))
        #expect(SessionPolicy.shouldRenew(age: 55, sinceLastWord: 0))
        #expect(SessionPolicy.failures(after: 3, age: 0.1) == 4)
        #expect(SessionPolicy.failures(after: 3, age: 20) == 0)
    }

    // MARK: In the model

    /// Plays back events instead of listening. Counts how often it was asked.
    private final class FakeRecognizer: VoiceRecognizer, @unchecked Sendable {
        var problem: VoiceProblem?
        private(set) var prepared = 0
        private(set) var isListening = false
        private(set) var hints: [String] = []
        private var continuation: AsyncThrowingStream<VoiceEvent, Error>.Continuation?

        func prepare(for locale: Locale) async throws {
            await MainActor.run { prepared += 1 }
            if let problem { throw problem }
        }

        func listen(in locale: Locale, hints: [String]) -> AsyncThrowingStream<VoiceEvent, Error> {
            self.hints = hints
            isListening = true
            return AsyncThrowingStream { continuation in
                self.continuation = continuation
                continuation.onTermination = { _ in self.isListening = false }
                continuation.yield(.ready)
            }
        }

        func hear(_ text: String, stretch: Int = 0) { continuation?.yield(.heard(Heard(stretch: stretch, words: ScriptText.words(in: text)))) }
        func fail(_ problem: VoiceProblem) { continuation?.finish(throwing: problem) }
    }

    @MainActor private func model(_ recognizer: FakeRecognizer, countdown: Int = 0) -> PrompterModel {
        let preferences = Preferences(defaults: nil)
        preferences.values.prompterOptions.followsVoice = true
        preferences.values.prompterOptions.countdown = countdown
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-prompter-\(UUID().uuidString)")
        let model = PrompterModel(preferences: preferences, directory: folder, defaults: nil, beat: .milliseconds(20), recognizer: recognizer)
        model.start()
        model.text = Self.talk
        return model
    }

    @MainActor @Test func voiceMovesTheScriptAndEndsIt() async throws {
        let recognizer = FakeRecognizer(), model = model(recognizer), state = NotchState()
        #expect(recognizer.prepared == 0)
        model.toggle(holding: state)
        #expect(model.phase == .preparing && state.holds == 1)
        try await eventually("Listening starts") { model.phase == .playing }
        recognizer.hear("Thanks for joining the launch today")
        try await eventually("The highlight follows") { model.cursor == 6 }
        #expect(model.layout.lines[model.layout.index(at: model.playback.position)].text.contains("The"))
        recognizer.hear(Self.talk, stretch: 1)
        try await eventually("The end stops it") { model.phase == .paused }
        #expect(model.isAtEnd && state.holds == 0)
        try await eventually("The microphone is off") { !recognizer.isListening }
    }

    @MainActor @Test func voiceStopsAtTheNextPart() async throws {
        let recognizer = FakeRecognizer(), model = model(recognizer), state = NotchState()
        defer { model.stop() }
        model.setVisible(true)
        model.text = "# One\nThanks for joining the launch today.\n# Two\nThe team worked on this project for months."
        model.toggleStops()
        model.toggle(holding: state)
        try await eventually("Listening starts") { model.phase == .playing }
        recognizer.hear("Thanks for joining the launch today")
        try await eventually("The first part is over") { model.isBetweenParts }
        #expect(model.phase == .paused && model.currentWord(at: model.playback.position) == 6 && !model.isAtEnd && state.holds == 1)
        try await eventually("The microphone is off") { !recognizer.isListening }
        model.toggle(holding: state)
        try await eventually("It listens again") { model.phase == .playing && recognizer.isListening }
        recognizer.hear("The team worked on this project for months")
        try await eventually("The end stops it") { model.isAtEnd && model.phase == .paused }
        #expect(state.holds == 0)
    }

    @MainActor @Test func pauseTurnsTheMicrophoneOffAndKeepsThePlace() async throws {
        let recognizer = FakeRecognizer(), model = model(recognizer), state = NotchState()
        model.toggle(holding: state)
        try await eventually("Listening starts") { model.phase == .playing }
        recognizer.hear("Thanks for joining")
        try await eventually("The highlight follows") { model.cursor == 3 }
        model.pause()
        try await eventually("The microphone is off") { !recognizer.isListening }
        model.toggle(holding: state)
        try await eventually("It listens again") { model.phase == .playing && recognizer.isListening }
        #expect(model.cursor == 3)
        model.stop()
        #expect(state.holds == 0)
    }

    @MainActor @Test func talkDuringTheCountIsIgnored() async throws {
        let recognizer = FakeRecognizer(), model = model(recognizer, countdown: 3)
        model.toggle(holding: NotchState())
        try await eventually("The count starts") { if case .counting = model.phase { true } else { false } }
        recognizer.hear("Thanks for joining the launch")
        try await eventually("The count ends") { model.phase == .playing }
        #expect(model.cursor == 0)
        model.stop()
    }

    @MainActor @Test func missingLanguageOffersSteadyScrolling() async throws {
        let recognizer = FakeRecognizer(), state = NotchState()
        recognizer.problem = .languageMissing("Nepali")
        let model = model(recognizer)
        model.toggle(holding: state)
        try await eventually("It says so") { model.voiceProblem == .languageMissing("Nepali") }
        #expect(model.phase == .paused && state.holds == 0 && !recognizer.isListening)
        model.scroll(.steady, holding: state)
        #expect(model.phase == .playing && model.voiceProblem == nil && !model.options.followsVoice)
        model.stop()
    }

    @MainActor @Test func failureWhileReadingKeepsThePlace() async throws {
        let recognizer = FakeRecognizer(), model = model(recognizer)
        model.toggle(holding: NotchState())
        try await eventually("Listening starts") { model.phase == .playing }
        recognizer.hear("Thanks for joining the launch today The team worked")
        try await eventually("The highlight follows") { model.cursor == 9 }
        recognizer.fail(.noMicrophone)
        try await eventually("It says so") { model.voiceProblem == .noMicrophone }
        #expect(model.phase == .paused)
        model.scroll(.steady, holding: NotchState())
        #expect(model.currentWord(at: model.playback.position) == 9)
        model.stop()
    }

    @MainActor @Test func accessIsAskedOnlyWhenVoiceIsTurnedOn() async throws {
        let recognizer = FakeRecognizer(), model = model(recognizer)
        model.setScrolling(.steady)
        model.toggle(holding: NotchState())
        #expect(model.phase == .playing)
        model.pause()
        #expect(recognizer.prepared == 0)
        model.setScrolling(.voice)
        try await eventually("It asks once") { recognizer.prepared == 1 }
        #expect(!recognizer.isListening && model.phase == .paused)
        model.stop()
    }
}
