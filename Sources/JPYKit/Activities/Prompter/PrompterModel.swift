import AppKit
import Observation

@MainActor @Observable
final class PrompterModel: ActivityModel {
    enum Phase: Equatable {
        case paused
        /// Getting the microphone and the language ready.
        case preparing
        case counting(Int)
        case playing
        /// Stopped only while the pointer rests on the tile.
        case peeking
    }
    enum Pane { case reading, editing, pace, rewriting }

    var pane = Pane.reading { didSet { if pane != oldValue { paneChanged() } } }
    private(set) var phase = Phase.paused { didSet { syncHold() } }
    private(set) var playback = Playback()
    private(set) var layout = ScriptLayout()
    /// The next word to read when the voice sets the pace. nil when time does.
    private(set) var cursor: Int?
    private(set) var isPointing = false
    /// Whether somebody talks, while that moves the text. nil when something else does.
    private(set) var isTalking: Bool?
    /// Came to rest and waits for a voice, so nothing has to be drawn.
    private(set) var isResting = false
    /// Stopped at the start of the next part, ready to go on.
    private(set) var isBetweenParts = false { didSet { syncHold() } }
    private(set) var take: Take?
    private(set) var isOnScreen = false
    private(set) var voiceProblem: VoiceProblem?
    private(set) var importFailure: String?
    /// The text before a rewrite was used.
    private(set) var replaced: String?
    /// Oldest first, so putting back goes one at a time.
    private var gone: [(script: PrompterScript, index: Int)] = []
    var removed: (script: PrompterScript, index: Int)? { gone.last }

    let archive: ScriptArchive
    let rewrite: ScriptRewrite

    static let sizeKey = "prompter.size"

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let beat: Duration
    @ObservationIgnored private let recognizer: any VoiceRecognizer
    @ObservationIgnored private let meter: any VoiceMeter
    @ObservationIgnored private var gate = VoiceGate()
    /// Somebody has talked since the text was last put somewhere.
    @ObservationIgnored private var hasTalked = false
    @ObservationIgnored private var follower = VoiceFollower(words: [])
    @ObservationIgnored private var frozen: Date?
    @ObservationIgnored private var isVisible = true
    /// The next play is a new start, so it counts down.
    @ObservationIgnored private var isFresh = true
    /// The first word of the next part, when the script stops there.
    @ObservationIgnored private var stopWord: Int?
    @ObservationIgnored private var frame = (width: 480.0, fontSize: 28.0)
    @ObservationIgnored private weak var held: NotchState?
    @ObservationIgnored private weak var state: NotchState?
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var quitObserver: NSObjectProtocol?

    /// `beat` is one step of the count before starting.
    init(preferences: Preferences, directory: URL = NoteStore.defaultDirectory, defaults: UserDefaults? = .standard, beat: Duration = .seconds(1),
         recognizer: any VoiceRecognizer = AppleVoice(), meter: any VoiceMeter = MicrophoneMeter(), writer: any ScriptWriter = AppleScriptWriter()) {
        self.preferences = preferences
        self.defaults = defaults
        self.beat = beat
        self.recognizer = recognizer
        self.meter = meter
        archive = ScriptArchive(directory: directory)
        rewrite = ScriptRewrite(writer: writer)
    }

    var compact: CompactItem? { nil }
    var options: PrompterOptions { preferences.values.prompterOptions }
    var script: PrompterScript { archive.library.selected }
    var text: String {
        get { script.text }
        set { if newValue != text { archive.library.selected.text = newValue; textChanged() } }
    }
    var isEditing: Bool {
        get { pane == .editing }
        set { pane = newValue ? .editing : .reading }
    }
    var hasScript: Bool { layout.words > 0 }
    var hasText: Bool { !script.isBlank }
    var isAtEnd: Bool { layout.length > 0 && playback.position >= layout.length }
    /// Shown at the end, until the reader goes somewhere else in the script.
    var finished: Take? { phase == .paused && isAtEnd && hasScript ? take.flatMap { $0.seconds >= 1 ? $0 : nil } : nil }
    /// Page Up and Page Down belong to the app in front unless there is something to read here.
    var wantsClicker: Bool { options.usesClicker && isOnScreen && hasScript && pane == .reading }
    /// Named parts, worth a menu.
    var hasParts: Bool { layout.parts.count > 1 && layout.parts[0].title != nil }
    /// Rewrite tools stay hidden in sample data and on Macs without the model.
    var canRewrite: Bool { rewrite.isAvailable && hasText }
    /// The controls make way for the text while it moves.
    var showsControls: Bool { phase == .paused || phase == .peeking || isPointing }
    var isMoving: Bool { phase == .playing && !isResting }
    /// Nobody should have to wonder whether the microphone is on.
    var isListening: Bool { phase == .playing && (cursor != nil || isTalking != nil) }

    /// Words per minute, from the target length when there is one.
    var speed: Double { script.length.map { Pace.speed(words: layout.words, seconds: $0) } ?? preferences.values.prompterSpeed }
    var isTooFast: Bool { script.length != nil && speed > Pace.comfortable }

    /// Fixed in demo mode, so the text stays still.
    func position(at date: Date) -> Double { playback.position(at: frozen ?? date) }

    func timeLeft(at date: Date) -> TimeInterval {
        if let cursor { return speed > 0 ? Double(layout.words - cursor) * 60 / speed : 0 }
        // While it waits for a voice it has no speed of its own.
        let rate = layout.rate(wordsPerMinute: speed)
        return rate > 0 ? (playback.length - position(at: date)) / rate : 0
    }

    func currentWord(at position: Double) -> Int { cursor ?? Int(layout.word(at: position)) }

    func start() {
        guard quitObserver == nil else { return }
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.keepPlace()
                self?.archive.flush()
            }
        }
        // The size used to live outside the options.
        if let size = defaults?.string(forKey: Self.sizeKey).flatMap(PrompterOptions.TextSize.init) {
            preferences.values.prompterOptions.textSize = size
            defaults?.removeObject(forKey: Self.sizeKey)
        }
        archive.loadIfNeeded()
        relayout()
        restorePlace()
    }

    func stop() {
        setVisible(false)
        rewrite.clear()
        asking?.cancel()
        quitObserver.map(NotificationCenter.default.removeObserver)
        quitObserver = nil
    }

    func setVisible(_ visible: Bool) {
        (isVisible, isOnScreen) = (visible, visible)
        syncHold()
        guard !visible else { return }
        pause()
        isPointing = false
        if case .working = rewrite.phase { rewrite.clear(); pane = .reading }
        archive.flush()
    }

    // MARK: Playing

    /// Starts, pauses, or skips the count. `state` keeps the panel open while the script moves.
    func toggle(holding state: NotchState) {
        self.state = state
        switch phase {
        case .playing, .preparing: pause()
        case .counting, .peeking: play()
        case .paused:
            guard hasScript, pane == .reading else { return }
            if isAtEnd { rewind() }
            // The pointer is still on the button, and the controls would hide the count.
            isPointing = false
            options.scrolling != .steady && frozen == nil ? listen() : begin()
        }
    }

    func pause() {
        isBetweenParts = false
        stopReading()
    }

    /// Stays open and ready at the next part, so nothing has to be found again before the next take.
    private func stopBetweenParts(at word: Int) {
        isBetweenParts = true
        stopReading()
        go(to: word)
    }

    private func stopReading() {
        run?.cancel()
        listening?.cancel()
        listening = nil
        (isTalking, isResting) = (nil, false)
        playback.pause(at: clock())
        noteSkips()
        take?.pause(at: currentWord(at: playback.position), clock())
        if phase != .paused { phase = .paused }
        keepPlace()
    }

    /// Ready to read a part again from its first word. Asked again there, it goes one part further back.
    func retake() {
        if !isBetweenParts { pause() }
        back()
    }

    /// Back to the start of the part, or of the one before when it has only just begun. Keeps reading.
    func back() {
        guard hasScript else { return }
        let word = currentWord(at: position(at: clock()))
        guard let index = layout.part(at: min(word, layout.words - 1)) else { return }
        let start = layout.parts[index].word
        // While the text moves nobody hits the first word exactly.
        let hasJustBegun = word - start <= (phase == .playing ? 5 : 0)
        go(to: hasJustBegun && index > 0 ? layout.parts[index - 1].word : start)
    }

    /// Starts the script, then goes to the next part each time.
    func next(holding state: NotchState) {
        switch phase {
        case .preparing: break
        case .paused where isAtEnd: break
        case .paused, .counting, .peeking: toggle(holding: state)
        case .playing:
            guard let index = layout.part(at: currentWord(at: position(at: clock()))), index + 1 < layout.parts.count else { return }
            go(to: layout.parts[index + 1].word)
        }
    }

    /// Goes to a word, reading or not.
    func go(to word: Int) {
        guard hasScript else { return }
        jump(to: word == 0 ? 0 : layout.position(ofWord: Double(word)), word: word)
        isFresh = true
    }

    /// To the first stretch that was left out, where it is marked.
    func showSkipped() {
        if let first = take?.skipped.first { reveal(first.lowerBound) }
    }

    private func reveal(_ word: Int) {
        playback.move(to: layout.readingPosition(ofWord: word), at: clock())
        cursor = nil
        isFresh = true
    }

    /// Moves by a number of lines, back or forward, without stopping.
    func move(by lines: Double) {
        guard hasScript else { return }
        jump(to: position(at: Date()) + lines)
        isFresh = playback.position == 0
    }

    /// The voice carries on from there too.
    private func jump(to position: Double, word: Int? = nil) {
        let reached = currentWord(at: self.position(at: clock()))
        noteSkips()
        hasTalked = false
        playback.move(to: position, at: clock())
        follow(from: word ?? lineStart)
        findStop()
        guard phase == .playing else { return }
        take?.pause(at: reached, clock())
        take?.play(from: currentWord(at: playback.position), at: clock())
        scheduleEnd()
    }

    private func follow(from word: Int) {
        guard pacing == .voice else { return cursor = nil }
        follower.move(to: word)
        cursor = follower.word
    }

    private func noteSkips() {
        guard pacing == .voice || cursor != nil else { return }
        for words in follower.skipped where take?.skipped.contains(words) == false { take?.skipped.append(words) }
        take?.skipped.sort { $0.lowerBound < $1.lowerBound }
    }

    /// Changes the speed everyone uses. A script with a target length keeps its own.
    func changeSpeed(by step: Double) {
        guard script.length == nil else { return }
        setSpeed(preferences.values.prompterSpeed + step)
    }

    func setSpeed(_ speed: Double) {
        preferences.values.prompterSpeed = min(max(speed, Pace.speeds.lowerBound), Pace.speeds.upperBound)
        syncRate()
    }

    func setLength(_ seconds: Int?) {
        archive.library.selected.length = seconds.map { min(max($0, Pace.lengths.lowerBound), Pace.lengths.upperBound) }
        syncRate()
    }

    /// Pointing at the moving text stops it and shows the controls, looking away carries on.
    func point(_ isInside: Bool) {
        isPointing = isInside
        if isInside, phase == .playing, options.pausesOnHover {
            run?.cancel()
            playback.pause(at: clock())
            take?.pause(at: currentWord(at: playback.position), clock())
            phase = .peeking
        } else if !isInside, phase == .peeking {
            play()
        }
    }

    private func clock() -> Date { frozen ?? Date() }

    private var lineStart: Int {
        let index = layout.index(at: playback.position)
        return layout.lines.indices.contains(index) ? layout.lines[index].firstWord : 0
    }

    private func rewind() {
        cursor = nil
        take = nil
        isFresh = true
        playback.move(to: 0, at: clock())
    }

    private func keepPlace() {
        guard frozen == nil else { return }
        let word = isAtEnd ? 0 : currentWord(at: playback.position), place = word > 0 ? word : nil
        if script.place != place { archive.library.selected.place = place }
    }

    private func restorePlace() {
        if let place = script.place, place < layout.words { go(to: place) }
    }

    private func begin() {
        if options.countdown > 0, isFresh { count() } else { play() }
    }

    private func count() {
        run?.cancel()
        let seconds = options.countdown
        phase = .counting(seconds)
        run = Task { [weak self, beat] in
            for left in (0..<seconds).reversed() {
                try? await Task.sleep(for: beat)
                guard !Task.isCancelled, let self else { return }
                if left == 0 { play() } else { phase = .counting(left) }
            }
        }
    }

    private func play() {
        phase = .playing
        // Talk before the start is not part of the script.
        if isFresh, isTalking != nil {
            gate.close()
            isTalking = false
        }
        (isPointing, isFresh, isBetweenParts) = (false, false, false)
        findStop()
        let word = currentWord(at: position(at: clock()))
        if take == nil { take = Take(from: word) }
        take?.play(from: word, at: clock())
        syncRate()
        playback.play(at: clock())
        if pacing == .voice { showPlace() }
        scheduleEnd()
    }

    private func scheduleEnd() {
        run?.cancel()
        isResting = false
        guard frozen == nil, pacing != .voice else { return }
        if isTalking == false { return rest() }
        run = Task { [weak self] in
            while let left = self?.timeToStop(at: Date()), left > 0 {
                try? await Task.sleep(for: .seconds(left))
                if Task.isCancelled { return }
            }
            self?.endStretch()
        }
    }

    /// Nobody talks. The last words are often said before the text gets there, so a silence on the last line means the end.
    private func rest() {
        run = Task { [weak self, beat] in
            try? await Task.sleep(for: .seconds(Playback.easing))
            guard !Task.isCancelled, let self else { return }
            isResting = true
            guard hasTalked, linesLeft <= 1 else { return }
            if linesLeft > 0 { try? await Task.sleep(for: beat * 5) }
            if !Task.isCancelled { endStretch() }
        }
    }

    private var linesLeft: Double { (stopWord.map(layout.end) ?? layout.length) - playback.position(at: clock()) }

    private func endStretch() {
        if let stopWord { return stopBetweenParts(at: stopWord) }
        playback.move(to: layout.length, at: clock())
        pause()
    }

    private func findStop() {
        let word = currentWord(at: position(at: clock()))
        let next = options.stopsAfterParts ? layout.part(at: word).map { $0 + 1 } : nil
        stopWord = next.flatMap { layout.parts.indices.contains($0) ? layout.parts[$0].word : nil }
    }

    private func timeToStop(at now: Date) -> TimeInterval {
        guard let stopWord, playback.rate > 0 else { return playback.timeLeft(at: now) }
        return (layout.end(beforeWord: stopWord) - playback.position(at: now)) / playback.rate
    }

    func toggleStops() { preferences.values.prompterOptions.stopsAfterParts.toggle() }

    private func syncRate() {
        let rate = layout.rate(wordsPerMinute: speed)
        switch pacing {
        case .steady: playback.setRate(rate, at: clock())
        case .speaking: playback.ease(to: isTalking == true ? rate : 0, at: clock())
        case .voice: playback.setRate(0, at: clock())
        }
        if phase == .playing { scheduleEnd() }
    }

    /// The only place that touches the count of holds, so each one is given back once.
    private func syncHold() {
        let isBusy = phase != .paused || isBetweenParts || pane == .rewriting
        let wanted = isBusy && isVisible && frozen == nil ? state : nil
        guard wanted !== held else { return }
        held?.holds -= 1
        wanted?.holds += 1
        held = wanted
    }

    // MARK: Voice

    /// Turning it on asks for access, so the first take is not interrupted.
    func setScrolling(_ scrolling: PrompterOptions.Scrolling) {
        pause()
        voiceProblem = nil
        asking?.cancel()
        preferences.values.prompterOptions.scrolling = scrolling
        if scrolling != .voice {
            if let cursor { playback.move(to: layout.position(ofWord: Double(cursor)), at: clock()) }
            cursor = nil
        }
        guard scrolling != .steady, frozen == nil else { return }
        asking = Task { [weak self, recognizer, meter, locale] in
            do { try await scrolling == .voice ? recognizer.prepare(for: locale) : meter.prepare() } catch {
                if !Task.isCancelled { self?.voiceProblem = error as? VoiceProblem ?? .stopped }
            }
        }
    }

    func dismissVoiceProblem() { voiceProblem = nil }

    /// Carries on another way, from the same place.
    func scroll(_ scrolling: PrompterOptions.Scrolling, holding state: NotchState) {
        setScrolling(scrolling)
        toggle(holding: state)
    }

    /// What moves the text now. The microphone is only on while something needs it.
    private var pacing: PrompterOptions.Scrolling { listening == nil ? .steady : options.scrolling }

    private var locale: Locale { ScriptText.locale(of: text) }

    private func listen() {
        voiceProblem = nil
        phase = .preparing
        listening?.cancel()
        options.scrolling == .speaking ? listenForTalk() : listenForWords()
    }

    private func listenForTalk() {
        (gate, isTalking, hasTalked, cursor) = (VoiceGate(), false, false, nil)
        listening = Task { [weak self, meter] in
            do {
                try await meter.prepare()
                for try await levels in meter.listen() {
                    guard !Task.isCancelled else { return }
                    self?.receive(levels)
                }
                guard !Task.isCancelled else { return }
                throw VoiceProblem.stopped
            } catch { self?.stopListening(for: error) }
        }
    }

    private func receive(_ levels: [Double]) {
        levels.forEach { gate.hear($0) }
        if phase == .preparing { begin() }
        guard gate.isOpen != isTalking else { return }
        isTalking = gate.isOpen
        guard phase == .playing else { return }
        hasTalked = true
        syncRate()
    }

    private func stopListening(for error: any Error) {
        guard !Task.isCancelled else { return }
        pause()
        voiceProblem = error as? VoiceProblem ?? .stopped
    }

    private func listenForWords() {
        let locale = locale, words = ScriptText.words(in: text)
        follower = VoiceFollower(words: words, locale: locale)
        follower.move(to: cursor ?? lineStart)
        cursor = follower.word
        listening = Task { [weak self, recognizer] in
            do {
                try await recognizer.prepare(for: locale)
                for try await event in recognizer.listen(in: locale, hints: VoiceHints.words(from: words)) {
                    guard !Task.isCancelled else { return }
                    self?.receive(event)
                }
                guard !Task.isCancelled else { return }
                throw VoiceProblem.stopped
            } catch { self?.stopListening(for: error) }
        }
    }

    private func receive(_ event: VoiceEvent) {
        switch event {
        case .ready: if phase == .preparing { begin() }
        case .heard(let heard):
            switch phase {
            case .playing:
                follower.hear(heard)
                showPlace()
            case .preparing, .counting:
                // Talk before the start is not part of the script.
                let start = follower.word
                follower.hear(heard)
                follower.move(to: start)
            case .paused, .peeking: break
            }
        }
    }

    private func showPlace() {
        cursor = follower.word
        if let stopWord, follower.word >= stopWord {
            // The time counts up to the last word of this part.
            cursor = stopWord
            return stopBetweenParts(at: stopWord)
        }
        guard !follower.isAtEnd else {
            playback.move(to: layout.length, at: clock())
            return pause()
        }
        playback.glide(to: layout.readingPosition(ofWord: follower.word), at: clock())
        // The last words are often swallowed. A short silence there means the end.
        run?.cancel()
        let end = stopWord ?? follower.wordCount
        guard end - follower.word <= 2, follower.word > 0 else { return }
        run = Task { [weak self, beat] in
            try? await Task.sleep(for: beat * 5)
            guard !Task.isCancelled, let self else { return }
            follower.move(to: end)
            showPlace()
        }
    }

    // MARK: Layout

    func use(width: Double, fontSize: Double) {
        guard frame != (width, fontSize) else { return }
        frame = (width, fontSize)
        relayout()
    }

    func cycleTextSize() {
        preferences.values.prompterOptions.textSize = switch options.textSize {
        case .small: .medium
        case .medium: .large
        case .large: .small
        }
    }

    private func relayout() {
        let word = layout.word(at: position(at: Date())), wasAtEnd = isAtEnd
        layout = ScriptLayout.make(text, width: frame.width, fontSize: frame.fontSize)
        playback.length = layout.length
        let place = cursor.map(layout.readingPosition) ?? layout.position(ofWord: word)
        playback.move(to: wasAtEnd ? layout.length : place, at: clock())
        if !hasScript { pause() }
        syncRate()
    }

    // MARK: Scripts

    /// One step back from a form or a message. False on the script itself.
    func escape() -> Bool {
        guard isVisible else { return false }
        if importFailure != nil || voiceProblem != nil {
            importFailure = nil
            voiceProblem = nil
            return true
        }
        switch pane {
        case .reading: return false
        case .rewriting: discardRewrite()
        case .editing, .pace: pane = .reading
        }
        return true
    }

    func select(_ id: UUID) {
        guard id != script.id else { return }
        switchScript { $0.select(id) }
        pane = .reading
    }

    func add(_ script: PrompterScript) {
        switchScript { $0.add(script) }
        pane = script.isBlank ? .editing : .reading
    }

    /// Adds the clipboard as a new script, so nothing is ever replaced.
    func paste(_ text: String?) {
        guard let text, text.contains(where: { !$0.isWhitespace }) else { return importFailure = "There is no text on the clipboard." }
        add(PrompterScript(text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    func rename(_ title: String) { archive.library.selected.title = title }

    func removeScript() {
        let blank = script.isBlank && script.title.isEmpty
        switchScript {
            let removed = $0.removeSelected()
            if !blank { gone.append(removed) }
        }
        pane = .reading
    }

    func putBack() {
        guard let removed = gone.popLast() else { return }
        switchScript { $0.restore(removed.script, at: removed.index) }
        pane = .reading
    }

    func open(files: [URL]) async {
        for url in files {
            do {
                add(try await Task.detached { try ScriptImport.script(from: url) }.value)
            } catch {
                importFailure = error.localizedDescription
            }
        }
    }

    func dismissImportFailure() { importFailure = nil }

    private func switchScript(_ change: (inout ScriptLibrary) -> Void) {
        pause()
        importFailure = nil
        voiceProblem = nil
        replaced = nil
        rewrite.clear()
        change(&archive.library)
        rewind()
        relayout()
        rewind()
        restorePlace()
    }

    private func textChanged() {
        replaced = nil
        (cursor, take) = (nil, nil)
        relayout()
    }

    private func paneChanged() {
        if pane != .reading { pause() }
        archive.flush()
        syncHold()
    }

    // MARK: Rewriting

    func startRewrite(_ kind: RewriteKind, holding state: NotchState) {
        self.state = state
        // Only a target length gives a word count. The chosen speed stays comfortable to say.
        let words = script.length.map { Int(Double($0) * min(preferences.values.prompterSpeed, Pace.comfortable) / 60) }
        rewrite.start(RewriteJob(kind: kind, text: text, words: kind == .fit || kind == .notes ? words : nil))
        pane = .rewriting
    }

    func useRewrite() {
        guard case .ready(let new) = rewrite.phase else { return }
        let old = text
        text = new
        replaced = old
        rewind()
        discardRewrite()
    }

    func discardRewrite() {
        rewrite.clear()
        pane = .editing
    }

    func undoRewrite() {
        guard let replaced else { return }
        text = replaced
        rewind()
    }

    // MARK: Demo

    /// As it looks while the text moves.
    func showDemoReading() { phase = .playing }

    /// As it looks while it waits for a voice, or for a language it does not have.
    func showDemoTalk(_ talks: Bool) { (phase, isTalking) = (.playing, talks) }
    func showDemoProblem(_ problem: VoiceProblem) { voiceProblem = problem }

    /// The end of a take that ran long and left a stretch out.
    func showDemoTake() {
        preferences.values.prompterOptions.followsVoice = true
        archive.library.selected.length = 30
        var take = Take(from: 0)
        take.play(from: 0, at: clock())
        take.pause(at: layout.words, clock() + 38)
        take.skipped = [21..<33]
        self.take = take
        cursor = nil
        playback.move(to: layout.length, at: clock())
    }

    func loadDemo() {
        frozen = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let text = """
        # Welcome
        Thanks for joining. Today I want to show you something small that changed how I work.
        [look up] Every day we look at the top of the screen a hundred times, and nothing ever happens there.
        # The idea
        So we asked a simple question. What if the notch was the most useful part of your Mac?
        # Demo
        Let me show you what that looks like, starting with the thing I use most.
        """
        archive.loadDemo(ScriptLibrary(PrompterScript(title: "Launch talk", text: text)))
        relayout()
        move(by: 2.4)
    }
}
