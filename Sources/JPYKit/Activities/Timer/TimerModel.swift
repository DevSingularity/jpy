import AppKit
import Observation

@MainActor @Observable
final class TimerModel: ActivityModel {
    enum Mode { case timer, stopwatch }

    var mode = Mode.timer
    var unit = TimerUnit.minute
    /// The idle timer is set up for focus rounds instead of a single length.
    var isFocusing = false
    /// Which of the two focus lengths the tape sets.
    var setsBreak = false
    private(set) var countdown = Countdown() { didSet { if countdown != oldValue { save() } } }
    private(set) var stopwatch = Stopwatch()
    private(set) var focusLog = FocusLog() { didSet { if focusLog != oldValue { save() } } }
    /// Refreshed when the shown second changes, for display only.
    private(set) var now = Date()
    /// The closed notch announces the end for a minute, or until the timer is seen.
    private(set) var announcesEnd = false

    static let presets = [1, 5, 10, 15, 25, 30, 60]
    static let fewPresets = [5, 15, 30]
    static let announcement: TimeInterval = 60
    static let storageKey = "timer.countdown"
    static let focusKey = "timer.focus"

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var frozen: Date?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var hush: Task<Void, Never>?
    @ObservationIgnored private var clockObserver: NSObjectProtocol?
    @ObservationIgnored private let sound = NSSound(named: "Glass")

    init(preferences: Preferences, defaults: UserDefaults? = .standard) {
        self.preferences = preferences
        self.defaults = defaults
    }

    var compact: CompactItem? {
        if countdown.isRunning {
            return item(TimerFormat.clock(countdown.secondsLeft(at: now)), symbol: "timer", progress: countdown.fractionLeft(at: now))
        }
        if case .paused = countdown.phase {
            return CompactItem(activity: .timer, symbol: "pause.fill", tint: Theme.secondary, text: TimerFormat.clock(countdown.secondsLeft(at: now)))
        }
        if announcesEnd { return item("Done", symbol: "bell.fill") }
        if stopwatch.isRunning { return item(TimerFormat.clock(Int(stopwatch.elapsed(at: now))), symbol: "stopwatch.fill") }
        return nil
    }

    private func item(_ text: String, symbol: String, progress: Double? = nil) -> CompactItem {
        CompactItem(activity: .timer, symbol: symbol, tint: Theme.orange, text: text, progress: progress)
    }

    func start() {
        guard clockObserver == nil else { return }
        clockObserver = NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clockChanged() }
        }
        if let log: FocusLog = saved(Self.focusKey) { focusLog = log }
        if let countdown: Countdown = saved(Self.storageKey) {
            self.countdown = countdown
            isFocusing = countdown.session != nil
        }
        // Ended while jpy was closed. Say so, but a late sound would only confuse.
        if finishIfDue() { announceEnd() }
        reschedule()
    }

    func stop() {
        setVisible(false)
        [ending, refresh, hush].forEach { $0?.cancel() }
        announcesEnd = false
        sound?.stop()
        clockObserver.map(NotificationCenter.default.removeObserver)
        clockObserver = nil
    }

    private func saved<Value: Decodable>(_ key: String) -> Value? {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    /// Ends and refreshes are planned from the old time, so plan them again.
    func clockChanged() {
        if countdown.isRunning, countdown.remaining(at: Date()) == 0 { finish() } else { reschedule() }
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            announcesEnd = false
            hush?.cancel()
            now = instant(Date())
        }
    }

    func loadDemo() {
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        frozen = date
        now = date
        countdown = Countdown(duration: 1500, phase: .running(end: date.addingTimeInterval(1104)))
        focusLog.add(at: date)
        focusLog.add(at: date)
    }

    /// Fixed in demo mode, so live views stay still.
    func instant(_ date: Date) -> Date { frozen ?? date }

    // MARK: Timer

    func setDuration(_ seconds: Int) {
        guard countdown.phase == .idle else { return }
        countdown.duration = min(max(seconds, 0), Countdown.longest)
    }

    func startTimer() { run(nil) }
    func startFocus() { run(.focus(minutes: preferences.values.focusMinutes)) }
    func startBreak() { run(.rest(minutes: preferences.values.breakMinutes)) }
    /// Runs the same thing again from the top.
    func restartTimer() { run(countdown.session) }
    func pauseTimer() { change { $0.pause(at: $1) } }
    func resumeTimer() { change { $0.resume(at: $1) } }
    func cancelTimer() { change { countdown, _ in (countdown.phase, countdown.session) = (.idle, nil) } }

    private func run(_ session: FocusSession?) {
        change {
            $0.session = session
            $0.start(at: $1)
        }
    }

    // MARK: Focus

    var roundsToday: Int { focusLog.rounds(on: now) }
    /// Seconds in the focus length the tape sets.
    var focusLength: Int { (setsBreak ? preferences.values.breakMinutes : preferences.values.focusMinutes) * 60 }
    var focusMinutes: Int { preferences.values.focusMinutes }
    var breakMinutes: Int { preferences.values.breakMinutes }

    func setFocusLength(_ seconds: Int) {
        let minutes = min(max(seconds, FocusSession.limits.lowerBound), FocusSession.limits.upperBound) / 60
        if setsBreak { preferences.values.breakMinutes = minutes } else { preferences.values.focusMinutes = minutes }
    }

    private func change(_ edit: (inout Countdown, Date) -> Void) {
        announcesEnd = false
        sound?.stop()
        edit(&countdown, instant(Date()))
        reschedule()
    }

    // MARK: Stopwatch

    func startStopwatch() {
        stopwatch.start(at: instant(Date()))
        reschedule()
    }

    func pauseStopwatch() {
        stopwatch.pause(at: instant(Date()))
        reschedule()
    }

    func resetStopwatch() {
        stopwatch = Stopwatch()
        reschedule()
    }

    // MARK: Scheduling

    private func reschedule() {
        ending?.cancel()
        refresh?.cancel()
        now = instant(Date())
        guard frozen == nil else { return }
        if countdown.isRunning {
            ending = Task { [weak self] in
                // App Nap would otherwise delay the end.
                let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Timer running")
                defer { ProcessInfo.processInfo.endActivity(activity) }
                // Loops because a clock change can move the end after the sleep began.
                while let left = self?.countdown.remaining(at: Date()), left > 0 {
                    try? await Task.sleep(for: .seconds(left), tolerance: .zero)
                    if Task.isCancelled { return }
                }
                self?.finish()
            }
        }
        if countdown.isRunning || stopwatch.isRunning {
            refresh = Task { [weak self] in
                while let wait = self?.untilNextSecond() {
                    try? await Task.sleep(for: .seconds(wait), tolerance: .milliseconds(20))
                    if Task.isCancelled { return }
                    self?.now = Date()
                }
            }
        }
    }

    private func untilNextSecond() -> TimeInterval {
        let date = Date()
        return DisplayTick.wait(countdown.isRunning ? countdown.remaining(at: date) : -stopwatch.elapsed(at: date))
    }

    private func finish() {
        guard finishIfDue() else { return }
        reschedule()
        if !isVisible { announceEnd() }
        if preferences.values.timerSound { sound?.play() }
    }

    private func finishIfDue() -> Bool {
        guard countdown.finishIfDue(at: Date()) else { return false }
        if case .finished(let end) = countdown.phase, countdown.session?.isFocus == true { focusLog.add(at: end) }
        return true
    }

    private func announceEnd() {
        guard case .finished(let end) = countdown.phase else { return }
        let left = Self.announcement - Date().timeIntervalSince(end)
        guard left > 0 else { return }
        announcesEnd = true
        hush?.cancel()
        hush = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left))
            guard !Task.isCancelled else { return }
            self?.announcesEnd = false
        }
    }

    private func save() {
        guard frozen == nil, let defaults else { return }
        if let data = try? JSONEncoder().encode(countdown) { defaults.set(data, forKey: Self.storageKey) }
        if let data = try? JSONEncoder().encode(focusLog) { defaults.set(data, forKey: Self.focusKey) }
    }
}
