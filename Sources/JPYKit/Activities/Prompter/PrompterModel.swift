import AppKit
import Observation

@MainActor @Observable
final class PrompterModel: ActivityModel {
    enum Phase: Equatable { case paused, counting(Int), playing }
    enum TextSize: String, CaseIterable { case small, medium, large }

    var text = "" { didSet { if text != oldValue { textChanged() } } }
    var isEditing = false { didSet { if isEditing { pause() } else { flush() } } }
    private(set) var phase = Phase.paused { didSet { syncHold() } }
    private(set) var playback = Playback()
    private(set) var layout = ScriptLayout()
    private(set) var textSize = TextSize.medium
    /// Set when the saved script exists but cannot be read. Nothing is written until it can.
    private(set) var loadFailure: String?
    private(set) var saveFailure: String?
    /// The script before it was replaced from the clipboard.
    private(set) var replaced: String?

    static let speeds = 60.0...300
    static let speedStep = 10.0
    static let sizeKey = "prompter.size"

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let store: ScriptStore
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let beat: Duration
    @ObservationIgnored private var frozen: Date?
    @ObservationIgnored private var saved: String?
    @ObservationIgnored private var frame = (width: 480.0, fontSize: 28.0)
    @ObservationIgnored private weak var held: NotchState?
    @ObservationIgnored private weak var state: NotchState?
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var quitObserver: NSObjectProtocol?

    /// `beat` is one step of the count before starting.
    init(preferences: Preferences, directory: URL = NoteStore.defaultDirectory, defaults: UserDefaults? = .standard, beat: Duration = .seconds(1)) {
        self.preferences = preferences
        store = ScriptStore(directory: directory)
        self.defaults = defaults
        self.beat = beat
    }

    var compact: CompactItem? { nil }
    var speed: Double { preferences.values.prompterSpeed }
    var hasScript: Bool { layout.words > 0 }
    var hasText: Bool { text.contains { !$0.isWhitespace } }
    var isAtEnd: Bool { layout.length > 0 && playback.position >= layout.length }

    /// Fixed in demo mode, so the text stays still.
    func position(at date: Date) -> Double { playback.position(at: frozen ?? date) }
    func timeLeft(at date: Date) -> TimeInterval { playback.timeLeft(at: frozen ?? date) }

    func start() {
        guard quitObserver == nil else { return }
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
        if let size = defaults?.string(forKey: Self.sizeKey).flatMap(TextSize.init) { textSize = size }
        if saved == nil { load() }
    }

    func stop() {
        setVisible(false)
        quitObserver.map(NotificationCenter.default.removeObserver)
        quitObserver = nil
    }

    func setVisible(_ visible: Bool) {
        guard !visible else { return }
        pause()
        flush()
    }

    // MARK: Playing

    /// Starts, pauses, or skips the count. `state` keeps the panel open while the script moves.
    func toggle(holding state: NotchState) {
        self.state = state
        switch phase {
        case .playing: pause()
        case .counting: play()
        case .paused:
            guard hasScript, !isEditing else { return }
            if isAtEnd { playback.move(to: 0, at: clock()) }
            if playback.position == 0 { count() } else { play() }
        }
    }

    func pause() {
        run?.cancel()
        playback.pause(at: clock())
        if phase != .paused { phase = .paused }
    }

    func restart() {
        pause()
        playback.move(to: 0, at: clock())
    }

    /// Moves by a number of lines, back or forward, without stopping.
    func move(by lines: Double) {
        guard hasScript else { return }
        playback.move(to: position(at: Date()) + lines, at: clock())
        if phase == .playing { scheduleEnd() }
    }

    func changeSpeed(by step: Double) {
        let speed = min(max(speed + step, Self.speeds.lowerBound), Self.speeds.upperBound)
        guard speed != self.speed else { return }
        preferences.values.prompterSpeed = speed
        syncRate()
    }

    private func clock() -> Date { frozen ?? Date() }

    private func count() {
        run?.cancel()
        phase = .counting(3)
        run = Task { [weak self, beat] in
            for left in [2, 1, 0] {
                try? await Task.sleep(for: beat)
                guard !Task.isCancelled, let self else { return }
                if left == 0 { play() } else { phase = .counting(left) }
            }
        }
    }

    private func play() {
        phase = .playing
        playback.play(at: clock())
        scheduleEnd()
    }

    private func scheduleEnd() {
        run?.cancel()
        guard frozen == nil else { return }
        run = Task { [weak self] in
            while let left = self?.playback.timeLeft(at: Date()), left > 0 {
                try? await Task.sleep(for: .seconds(left))
                if Task.isCancelled { return }
            }
            self?.pause()
        }
    }

    private func syncRate() {
        playback.setRate(layout.rate(wordsPerMinute: speed), at: clock())
        if phase == .playing { scheduleEnd() }
    }

    /// The only place that touches the count of holds, so each one is given back once.
    private func syncHold() {
        let wanted = phase == .paused || frozen != nil ? nil : state
        guard wanted !== held else { return }
        held?.holds -= 1
        wanted?.holds += 1
        held = wanted
    }

    // MARK: Layout

    func use(width: Double, fontSize: Double) {
        guard frame != (width, fontSize) else { return }
        frame = (width, fontSize)
        relayout()
    }

    func cycleTextSize() {
        textSize = switch textSize {
        case .small: .medium
        case .medium: .large
        case .large: .small
        }
        if frozen == nil { defaults?.set(textSize.rawValue, forKey: Self.sizeKey) }
    }

    private func relayout() {
        let word = layout.word(at: position(at: Date()))
        layout = ScriptLayout.make(text, width: frame.width, fontSize: frame.fontSize)
        playback.length = layout.length
        playback.move(to: layout.position(ofWord: word), at: clock())
        if !hasScript { pause() }
        syncRate()
    }

    // MARK: Text

    func replace(with new: String?) {
        guard let new, new != text, new.contains(where: { !$0.isWhitespace }) else { return }
        let old = text
        text = new
        replaced = old.isEmpty ? nil : old
        restart()
    }

    func undoReplace() {
        guard let replaced else { return }
        text = replaced
        restart()
    }

    private func textChanged() {
        replaced = nil
        relayout()
        saving?.cancel()
        guard frozen == nil, saved != nil, text != saved else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { self?.flush() }
        }
    }

    func load() {
        do {
            let text = try store.load() ?? ""
            saved = text
            loadFailure = nil
            self.text = text
        } catch {
            loadFailure = error.localizedDescription
        }
    }

    func flush() {
        saving?.cancel()
        guard frozen == nil, let saved, text != saved else { return }
        do {
            try store.save(text)
            self.saved = text
            saveFailure = nil
        } catch {
            saveFailure = error.localizedDescription
        }
    }

    func loadDemo() {
        frozen = Date(timeIntervalSinceReferenceDate: 800_000_000)
        text = """
        Thanks for joining. Today I want to show you something small that changed how I work.
        Every day we look at the top of the screen a hundred times, and nothing ever happens there.
        So we asked a simple question. What if the notch was the most useful part of your Mac?
        Let me show you what that looks like, starting with the thing I use most.
        """
        move(by: 2.4)
    }
}
