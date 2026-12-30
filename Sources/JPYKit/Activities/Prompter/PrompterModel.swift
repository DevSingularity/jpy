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
    @ObservationIgnored private var follower = VoiceFollower(words: [])
    @ObservationIgnored private var frozen: Date?
    @ObservationIgnored private var isVisible = true
    @ObservationIgnored private var frame = (width: 480.0, fontSize: 28.0)
    @ObservationIgnored private weak var held: NotchState?
    @ObservationIgnored private weak var state: NotchState?
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var quitObserver: NSObjectProtocol?

    /// `beat` is one step of the count before starting.
    init(preferences: Preferences, directory: URL = NoteStore.defaultDirectory, defaults: UserDefaults? = .standard, beat: Duration = .seconds(1),
         recognizer: any VoiceRecognizer = AppleVoice(), writer: any ScriptWriter = AppleScriptWriter()) {
        self.preferences = preferences
        self.defaults = defaults
        self.beat = beat
        self.recognizer = recognizer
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
    /// Rewrite tools stay hidden in sample data and on Macs without the model.
    var canRewrite: Bool { rewrite.isAvailable && hasText }
    /// The controls make way for the text while it moves.
    var showsControls: Bool { phase == .paused || phase == .peeking || isPointing }

    /// Words per minute, from the target length when there is one.
    var speed: Double { script.length.map { Pace.speed(words: layout.words, seconds: $0) } ?? preferences.values.prompterSpeed }
    var isTooFast: Bool { script.length != nil && speed > Pace.comfortable }

    /// Fixed in demo mode, so the text stays still.
    func position(at date: Date) -> Double { playback.position(at: frozen ?? date) }

    func timeLeft(at date: Date) -> TimeInterval {
        if let cursor { return speed > 0 ? Double(layout.words - cursor) * 60 / speed : 0 }
        return playback.timeLeft(at: frozen ?? date)
    }

    func currentWord(at position: Double) -> Int { cursor ?? Int(layout.word(at: position)) }

    func start() {
        guard quitObserver == nil else { return }
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.archive.flush() }
        }
        // The size used to live outside the options.
        if let size = defaults?.string(forKey: Self.sizeKey).flatMap(PrompterOptions.TextSize.init) {
            preferences.values.prompterOptions.textSize = size
            defaults?.removeObject(forKey: Self.sizeKey)
        }
        archive.loadIfNeeded()
        relayout()
    }

    func stop() {
        setVisible(false)
        rewrite.clear()
        asking?.cancel()
        quitObserver.map(NotificationCenter.default.removeObserver)
        quitObserver = nil
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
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
            options.followsVoice && frozen == nil ? listen() : begin()
        }
    }

    func pause() {
        run?.cancel()
        listening?.cancel()
        listening = nil
        playback.pause(at: clock())
        if phase != .paused { phase = .paused }
    }

    func restart() {
        pause()
        rewind()
    }

    /// Moves by a number of lines, back or forward, without stopping.
    func move(by lines: Double) {
        guard hasScript else { return }
        playback.move(to: position(at: Date()) + lines, at: clock())
        if listening != nil {
            follower.move(to: lineStart)
            cursor = follower.word
        } else {
            cursor = nil
        }
        if phase == .playing { scheduleEnd() }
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
        playback.move(to: 0, at: clock())
    }

    private func begin() {
        if options.countdown > 0, playback.position == 0 { count() } else { play() }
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
        isPointing = false
        syncRate()
        playback.play(at: clock())
        if listening != nil { showPlace() }
        scheduleEnd()
    }

    private func scheduleEnd() {
        run?.cancel()
        guard frozen == nil, listening == nil else { return }
        run = Task { [weak self] in
            while let left = self?.playback.timeLeft(at: Date()), left > 0 {
                try? await Task.sleep(for: .seconds(left))
                if Task.isCancelled { return }
            }
            self?.pause()
        }
    }

    private func syncRate() {
        playback.setRate(listening == nil ? layout.rate(wordsPerMinute: speed) : 0, at: clock())
        if phase == .playing { scheduleEnd() }
    }

    /// The only place that touches the count of holds, so each one is given back once.
    private func syncHold() {
        let isBusy = phase != .paused || pane == .rewriting
        let wanted = isBusy && isVisible && frozen == nil ? state : nil
        guard wanted !== held else { return }
        held?.holds -= 1
        wanted?.holds += 1
        held = wanted
    }

    // MARK: Voice

    /// Turning it on asks for access, so the first take is not interrupted.
    func setFollowsVoice(_ follows: Bool) {
        pause()
        voiceProblem = nil
        asking?.cancel()
        preferences.values.prompterOptions.followsVoice = follows
        if !follows {
            if let cursor { playback.move(to: layout.position(ofWord: Double(cursor)), at: clock()) }
            cursor = nil
        }
        guard follows, frozen == nil else { return }
        asking = Task { [weak self, recognizer, locale] in
            do { try await recognizer.prepare(for: locale) } catch {
                if !Task.isCancelled { self?.voiceProblem = error as? VoiceProblem ?? .stopped }
            }
        }
    }

    func dismissVoiceProblem() { voiceProblem = nil }

    /// Carries on without the microphone, from the same place.
    func scrollSteadily(holding state: NotchState) {
        setFollowsVoice(false)
        toggle(holding: state)
    }

    private var locale: Locale { ScriptText.locale(of: text) }

    private func listen() {
        voiceProblem = nil
        phase = .preparing
        let locale = locale, words = ScriptText.words(in: text)
        follower = VoiceFollower(words: words, locale: locale)
        follower.move(to: cursor ?? lineStart)
        cursor = follower.word
        listening?.cancel()
        listening = Task { [weak self, recognizer] in
            do {
                try await recognizer.prepare(for: locale)
                for try await event in recognizer.listen(in: locale, hints: VoiceHints.words(from: words)) {
                    guard !Task.isCancelled else { return }
                    self?.receive(event)
                }
                guard !Task.isCancelled else { return }
                throw VoiceProblem.stopped
            } catch {
                guard !Task.isCancelled, let self else { return }
                pause()
                voiceProblem = error as? VoiceProblem ?? .stopped
            }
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
        guard !follower.isAtEnd else {
            playback.move(to: layout.length, at: clock())
            return pause()
        }
        playback.glide(to: layout.readingPosition(ofWord: follower.word), at: clock())
        // The last words are often swallowed. A short silence there means the end.
        run?.cancel()
        guard follower.wordCount - follower.word <= 2, follower.word > 0 else { return }
        run = Task { [weak self, beat] in
            try? await Task.sleep(for: beat * 5)
            guard !Task.isCancelled, let self else { return }
            follower.move(to: follower.wordCount)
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
    }

    private func textChanged() {
        replaced = nil
        cursor = nil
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

    func loadDemo() {
        frozen = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let text = """
        Thanks for joining. Today I want to show you something small that changed how I work.
        [look up] Every day we look at the top of the screen a hundred times, and nothing ever happens there.
        So we asked a simple question. What if the notch was the most useful part of your Mac?
        Let me show you what that looks like, starting with the thing I use most.
        """
        archive.loadDemo(ScriptLibrary(PrompterScript(title: "Launch talk", text: text)))
        relayout()
        move(by: 2.4)
    }
}
