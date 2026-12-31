import Foundation
import Testing
@testable import JPYKit

/// Rooms made of numbers. The voices are the levels of three system voices reading a text, one letter for each step.
private enum Sound {
    static let voices = [
        "English": #",231IZ[ZZZZZTGKJHI?9GWZYWQMJSSXZZYYYXYXYXXXVUUTSOG?,###########JRQXXRMHVZZZZZZYYYYZYXYWUUXY[[[YYXQE9GRQXXSSUUUTVZZYYYVXZZ[[ZZYSKFFGVZZYYXVH>DXZYYZZXRKGHJFQZZZ[[[[[ZZXTOIVYYYWOD9HSTSUYZYZYZY[YTOTN=FMMQW[ZZYYXXZYYYXXVTWYYYYXXUVRPKC6#79,##########JYZZWONXZZ[ZZTNGSZYZZZZZXWZZZZWWXY[YWK?ENXYUI>.IXYVKAENNTY[Z[ZWM>3IXYTMH?FVZWRKGIG)GSZYZZYZZZZYYYVTQMUZZZYYZXQWZZZZXRLB8LOOTYYYYYYXWXUUTSUTROIDABA>1#########AWXYYYZZYYZZZUJ@@IZZYZZYXYZZYXOOXYYXVTRLXYZZYZXOC8DWZXZYUMD8*5JXZYYXXWWUSQME;##"#,
        "German": #"JLNZZZXVVVVQ@=JMY[YXWSH8,#######)LMT\\ZWSNA:>ED@SXZYWRQRWZ[ZXWP>DLT[YNFFY[[[ZZTEAY[ZZYXVNFFV[[YYTSSPB##AFE?5%#########X\YTNMMJIVWWZZYRMMLMD+EPZZXSKWYYYXVRMNMJKAAWYVM6AHGHY\ZXSOD<BB%>JJTY\ZZYXWVWYYWPF<2#,/6=FUYZZYXWWQJVWWVUSLA/+&######%LMS\\ZWSL?:BDTXX[ZZYXYWWWYYYXRFMYZXWWSICG[[ZYXVO5DGFDDGX[ZZXPHXYXVWWVRW[[YVI2JIKNSUYVVOD'#<FEA9+#########FRPQXZZYYRHFVXWVM;GLMUYZZYWQA7INPQPPUZYYZYZYYXWXWWVMJXZ[YURPSXZYWXWUU[ZYO8*9JVXW[ZYYXWWSJ:V[ZYVOE@B5ARZZXVWUQK=MYZZYRHET[YYQKVYVWWWWWTNTZYYX"#,
        "Japanese": #"*####CGRZZ[[ZZYXWTOSZZZZXQA(*-.+$###@VXS@-9IWZYVONQPPPRXXXUVVVTH5#?W[ZYRHT[ZYUH5#CFMXYZYYYXXUQXYXXSHO[[ZWI4#4PZ[ZZYXXTLEWYYWUQKAMY[ZYXXWVUSRSUUTRNHC??<964&1//########GTY[YP=,5RZZXSLQQONPWWXXXZ[ZVOJIKSXWI6#@XZZZVV[[ZYTD/:EGIF7*CNY[YR?..QZZYYXXXWTK7#GLTXXYYXXYXWP9##/HY[ZZTF*),-+%######<JLNUZZZZZYYXQ:6>MZ[ZWXXY[ZYWUWWXYYWXXZYYWX[[XL+,'#DVXXVWXXXWWUNE?AGWZXTLMSNG4#DXZ[ZZYXWUM;%;OXXXWYXYYVUWXZ[[ZYXWVUSRSVTSQMEA>>:961.10,########LWZ[[ZZYWVVXXXYYXRA#$:DLOPWYYUJ1##.1.###/OXZZVF5#CXZY"#,
    ]

    /// In decibels, with the louder tenth above `level`.
    static func voice(_ name: String, at level: Double = -30) -> [Double] { voices[name, default: ""].utf8.map { Double($0) - 90 + level } }
    static func silence(_ seconds: Double) -> [Double] { [Double](repeating: -200, count: Int(seconds / VoiceGate.step)) }

    /// Never quite the same from one moment to the next.
    static func room(_ sound: [Double], at level: Double) -> [Double] {
        var random = Seeded(state: 5)
        return sound.map { 10 * log10(pow(10, $0 / 10) + pow(10, (level + .random(in: -1...1, using: &random)) / 10)) }
    }

    /// Real sound this time, so that the way from the microphone is part of it.
    static func noise(_ seconds: Double, at level: Double, _ shape: (Double) -> Double = { _ in 1 }) -> [Float] {
        var random = Seeded(state: 9), last = 0.0
        return (0..<Int(seconds * rate)).map { place in
            last = 0.9 * last + .random(in: -1...1, using: &random)
            return Float(last * pow(10, level / 20) * shape(Double(place) / rate))
        }
    }

    static let rate = 16_000.0

    /// Fast, and louder than most people talk. Each key sounds when it goes down and when it comes up.
    static func keys(_ seconds: Double, perSecond: Double) -> [Float] {
        var random = Seeded(state: 3), next = 0.2, strokes: [(at: Double, loud: Double)] = []
        while next < seconds {
            strokes += [(next, .random(in: 0.4...1, using: &random)), (next + 0.07, 0.4)]
            next += .random(in: 0.4...1.6, using: &random) / perSecond
        }
        strokes.sort { $0.at < $1.at }
        var first = 0
        return noise(seconds, at: -20) { time in
            while first < strokes.count, strokes[first].at < time - 0.15 { first += 1 }
            return 0.003 + strokes[first...].prefix { $0.at <= time }.reduce(0) { $0 + $1.loud * exp(($1.at - time) / 0.01) }
        }
    }

    static func levels(_ samples: [Float]) -> [Double] {
        var loudness = Loudness(sampleRate: rate)
        return loudness.levels(of: samples)
    }
}

@Suite struct VoiceGateTests {
    /// For each step, whether the text would move.
    private func moves(_ levels: [Double]) -> [Bool] {
        var gate = VoiceGate()
        return levels.map { gate.hear($0); return gate.isOpen }
    }

    private func seconds(_ moves: some Collection<Bool>) -> Double { Double(moves.filter { $0 }.count) * VoiceGate.step }
    private func stops(_ moves: [Bool]) -> Int { zip(moves, moves.dropFirst()).filter { $0 && !$1 }.count }

    @Test(arguments: ["English", "German", "Japanese"], [(voice: -30.0, room: -60.0), (-30, -45), (-46, -60), (-40, -53)])
    func followsSomebodyWhoTalks(language: String, levels: (voice: Double, room: Double)) {
        let voice = Sound.voice(language, at: levels.voice), before = Int(3 / VoiceGate.step)
        let moves = moves(Sound.room(Sound.silence(3) + voice + Sound.silence(3), at: levels.room))
        #expect(seconds(moves.prefix(before)) == 0, "Nobody talks yet")
        #expect((moves.firstIndex(of: true) ?? .max) < before + Int(1.7 / VoiceGate.step), "The slowest is a voice in a loud room")
        #expect(seconds(moves.dropFirst(before).prefix(voice.count)) > 0.8 * Double(voice.count) * VoiceGate.step)
        #expect(stops(moves) <= 3, "Only at the end of sentences")
        #expect(seconds(moves.suffix(before - 60)) == 0, "Over a good second after the last word")
    }

    @Test func aShortPauseDoesNotStopIt() {
        let voice = Sound.voice("English"), sentence = voice[80..<170]
        func stops(pause: Double) -> Int { self.stops(moves(Sound.room(Sound.silence(2) + sentence + Sound.silence(pause) + sentence, at: -58))) }
        #expect(stops(pause: 0.2) == 0 && stops(pause: 0.4) == 0)
        #expect(stops(pause: 2) == 1)
    }

    @Test func aFanDoesNotStartIt() {
        let isOn: (Double) -> Double = { $0 < 5 ? 0.02 : 1 }, speedsUp: (Double) -> Double = { min(1, 0.02 + $0 / 12) }
        for shape in [{ _ in 1 }, isOn, speedsUp] as [(Double) -> Double] {
            #expect(seconds(moves(Sound.levels(Sound.noise(15, at: -35, shape)))) == 0)
        }
    }

    @Test(arguments: [3.0, 6, 9]) func typingDoesNotStartIt(keysPerSecond: Double) {
        #expect(seconds(moves(Sound.levels(Sound.keys(20, perSecond: keysPerSecond)))) < 1)
    }

    /// The room gets louder while somebody talks. It still hears them, and still notices the end.
    @Test func findsTheLevelOfTheRoomAgain() {
        let voice = Sound.voice("German"), quiet = Sound.room(Sound.silence(2) + voice, at: -60), loud = Sound.room(voice + Sound.silence(4), at: -42)
        let moves = moves(quiet + loud)
        #expect(seconds(moves.dropFirst(quiet.count).prefix(voice.count)) > 0.75 * Double(voice.count) * VoiceGate.step)
        #expect(seconds(moves.suffix(100)) == 0)
    }

    @Test func aMicrophoneThatIsOffSaysNothing() {
        let off = Sound.levels([Float](repeating: 0, count: 16_000))
        #expect(off.count == 50 && off.allSatisfy { $0 == -.infinity } && !moves(off).contains(true))
        #expect(Sound.levels([Float](repeating: 0.5, count: 16_000)).allSatisfy { $0 < 0 && $0.isFinite })
        #expect(moves([]).isEmpty)
    }
}

@Suite struct SoftScrollingTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

    /// How far it moves in each hundredth of a second.
    private func steps(_ play: Playback, from start: Double, to end: Double) -> [Double] {
        let places = stride(from: start, through: end, by: 0.01).map { play.position(at: t0 + $0) }
        return zip(places, places.dropFirst()).map { $1 - $0 }
    }

    @Test func startsAndStopsWithoutAJolt() {
        var play = Playback()
        play.length = 100
        play.ease(to: 0, at: t0)
        play.play(at: t0)
        #expect(play.position(at: t0 + 5) == 0)
        play.ease(to: 2, at: t0 + 5)
        var all = steps(play, from: 5, to: 8)
        play.ease(to: 0, at: t0 + 8)
        all += steps(play, from: 8, to: 9)
        #expect(zip(all, all.dropFirst()).allSatisfy { abs($1 - $0) < 0.001 }, "The speed never jumps")
        #expect(abs((all.max() ?? 0) - 0.02) < 0.0001 && all.allSatisfy { $0 >= -0.000001 }, "Full speed in between, and never backwards")
        #expect(abs(play.position(at: t0 + 9) - (3 * 2)) < 0.01, "What it loses at the start it makes up at the end")
        #expect(play.position(at: t0 + 60) == play.position(at: t0 + 9))
    }

    @Test func turnsRoundHalfway() {
        var play = Playback()
        play.length = 100
        play.play(at: t0)
        play.ease(to: 2, at: t0)
        let up = steps(play, from: 0, to: 0.3)
        play.ease(to: 0, at: t0 + 0.3)
        let down = steps(play, from: 0.3, to: 1.2)
        #expect(abs((up.last ?? 0) - (down.first ?? 1)) < 0.001 && abs(down.last ?? 1) < 0.0001)
    }

    @Test func movingByHandKeepsTheSpeed() {
        var play = Playback()
        play.length = 100
        play.play(at: t0)
        play.ease(to: 2, at: t0)
        play.move(to: 50, at: t0 + 3)
        #expect(abs(play.position(at: t0 + 4) - 52) < 0.0001)
        play.pause(at: t0 + 4)
        #expect(abs(play.position(at: t0 + 9) - 52) < 0.0001)
    }
}

@MainActor @Suite struct PrompterTalkTests {
    /// Stands in for the microphone.
    private final class FakeMeter: VoiceMeter, @unchecked Sendable {
        var prepared = 0
        var isListening = false
        var problem: VoiceProblem?
        private var continuation: AsyncThrowingStream<[Double], Error>.Continuation?

        func prepare() async throws {
            prepared += 1
            if let problem { throw problem }
        }

        func listen() -> AsyncThrowingStream<[Double], Error> {
            isListening = true
            return AsyncThrowingStream { continuation in
                self.continuation = continuation
                continuation.onTermination = { _ in self.isListening = false }
                continuation.yield([])
            }
        }

        func hear(_ levels: [Double]) { send(Sound.room(levels, at: -60)) }
        func send(_ levels: [Double]) { continuation?.yield(levels) }
        func talk() { hear(Sound.silence(1) + Sound.voice("English").prefix(60)) }
        func fail(_ problem: VoiceProblem) { continuation?.finish(throwing: problem) }
    }

    private let meter = FakeMeter(), state = NotchState()

    /// The text moves in real time, and a busy machine can take minutes for one step.
    private let endless = String(repeating: "The team worked on this project for months. ", count: 500)

    private func model(_ text: String = "Thanks for joining the launch today. The team worked on this project for months. We are very proud of it and of everybody who helped.") -> PrompterModel {
        let preferences = Preferences(defaults: nil)
        preferences.values.prompterOptions.scrolling = .speaking
        preferences.values.prompterOptions.countdown = 0
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-prompter-\(UUID().uuidString)")
        let model = PrompterModel(preferences: preferences, directory: folder, defaults: nil, beat: .milliseconds(20), meter: meter)
        model.start()
        model.text = text
        return model
    }

    @Test func movesWhileSomebodyTalksAndWaitsInSilence() async throws {
        let model = model(endless)
        defer { model.stop() }
        #expect(meter.prepared == 0)
        model.toggle(holding: state)
        #expect(model.phase == .preparing && state.holds == 1)
        try await eventually("Listening starts") { model.phase == .playing }
        #expect(model.isTalking == false && model.isListening && model.cursor == nil)
        try await eventually("Nothing is drawn while it waits") { model.isResting && !model.isMoving }
        #expect(model.position(at: Date() + 60) == 0 && model.timeLeft(at: Date()) > 5)
        meter.talk()
        try await eventually("It moves") { model.isTalking == true && model.isMoving }
        #expect(model.position(at: Date() + 5) > 1)
        meter.hear(Sound.silence(3))
        try await eventually("It waits") { model.isTalking == false && model.isResting }
        #expect(model.phase == .playing && model.position(at: Date()) == model.position(at: Date() + 60) && model.position(at: Date()) > 0)
        model.pause()
        #expect(model.isTalking == nil && state.holds == 0)
        try await eventually("The microphone is off") { !meter.isListening }
    }

    @Test func aSilenceOnTheLastLineIsTheEnd() async throws {
        let model = model()
        defer { model.stop() }
        model.toggle(holding: state)
        try await eventually("Listening starts") { model.phase == .playing }
        model.move(by: 99)
        model.move(by: -0.5)
        try await eventually("It rests") { model.isResting }
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.phase == .playing, "Nobody has said the last line yet")
        meter.talk()
        try await eventually("Somebody talks") { model.isTalking == true || model.phase == .paused }
        meter.hear(Sound.silence(3))
        try await eventually("The end") { model.phase == .paused && model.isAtEnd }
        #expect(state.holds == 0)
    }

    @Test func aShortPartWaitsUntilSomebodyReadsIt() async throws {
        let model = model("# One\nHello.\n# Two\nThe team worked on this project for months.")
        defer { model.stop() }
        model.toggleStops()
        model.toggle(holding: state)
        try await eventually("It rests") { model.isResting }
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.phase == .playing && !model.isBetweenParts)
        meter.talk()
        meter.hear(Sound.silence(3))
        try await eventually("The first part is over") { model.isBetweenParts }
        #expect(model.currentWord(at: model.playback.position) == 1)
    }

    @Test func theMicrophoneIsAskedForWhenItIsChosen() async throws {
        let model = model()
        defer { model.stop() }
        model.setScrolling(.steady)
        model.toggle(holding: state)
        #expect(model.phase == .playing && model.isTalking == nil)
        model.pause()
        #expect(meter.prepared == 0)
        model.setScrolling(.speaking)
        try await eventually("It asks once") { meter.prepared == 1 }
        #expect(!meter.isListening && model.phase == .paused && !model.options.followsVoice && model.options.movesWhileSpeaking)
    }

    /// The mute button of a headset, or the one in Tools. The microphone goes on, with no sound at all in it.
    @Test func aMicrophoneThatIsMutedStopsTheText() async throws {
        let model = model(endless)
        defer { model.stop() }
        model.toggle(holding: state)
        try await eventually("Listening starts") { model.phase == .playing }
        meter.talk()
        try await eventually("It moves") { model.isTalking == true && model.isMoving }
        for _ in 0..<30 { meter.send(Sound.levels([Float](repeating: 0, count: 1600))) }
        try await eventually("It waits") { model.isTalking == false && model.isResting }
        #expect(model.phase == .playing)
        meter.talk()
        try await eventually("It goes on") { model.isTalking == true && model.isMoving }
    }

    @Test func aProblemNeverLeavesTheReaderStuck() async throws {
        let model = model()
        defer { model.stop() }
        meter.problem = .microphoneDenied
        model.toggle(holding: state)
        try await eventually("It says so") { model.voiceProblem == .microphoneDenied }
        #expect(model.phase == .paused && state.holds == 0 && VoiceProblem.microphoneDenied.instead == .steady)
        model.scroll(.steady, holding: state)
        #expect(model.phase == .playing && model.voiceProblem == nil)
        #expect(VoiceProblem.languageMissing("Nepali").instead == .speaking, "Loudness has no language")
    }
}
