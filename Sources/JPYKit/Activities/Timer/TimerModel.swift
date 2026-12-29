import AppKit
import Observation

@MainActor @Observable
final class TimerModel: ActivityModel {
    enum Mode { case timer, stopwatch }

    var mode = Mode.timer
    var unit = TimerUnit.minute
    private(set) var countdown = Countdown() { didSet { if countdown != oldValue { save() } } }
    private(set) var stopwatch = Stopwatch()
    /// Refreshed when the shown second changes, for display only.
    private(set) var now = Date()
    /// The closed notch announces the end for a minute, or until the timer is seen.
    private(set) var announcesEnd = false

    static let presets = [1, 5, 10, 15, 25, 30, 60]
    static let announcement: TimeInterval = 60
    static let storageKey = "timer.countdown"

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var frozen: Date?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var hush: Task<Void, Never>?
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
        guard let data = defaults?.data(forKey: Self.storageKey),
              let saved = try? JSONDecoder().decode(Countdown.self, from: data) else { return }
        countdown = saved
        // Ended while jpy was closed. Say so, but a late sound would only confuse.
        if countdown.finishIfDue(at: Date()) { announceEnd() }
        reschedule()
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            announcesEnd = false
            hush?.cancel()
        }
    }

    func loadDemo() {
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        frozen = date
        now = date
        countdown = Countdown(duration: 1500, phase: .running(end: date.addingTimeInterval(1104)))
    }

    /// Fixed in demo mode, so live views stay still.
    func instant(_ date: Date) -> Date { frozen ?? date }

    // MARK: Timer

    func setDuration(_ seconds: Int) {
        guard countdown.phase == .idle else { return }
        countdown.duration = min(max(seconds, 0), Countdown.longest)
    }

    func startTimer() { change { $0.start(at: $1) } }
    func pauseTimer() { change { $0.pause(at: $1) } }
    func resumeTimer() { change { $0.resume(at: $1) } }
    func cancelTimer() { change { countdown, _ in countdown.phase = .idle } }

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

    /// Time until the shown second changes, plus a hair so rounding lands on the new one.
    private func untilNextSecond() -> TimeInterval {
        let date = Date()
        let left = countdown.isRunning ? countdown.remaining(at: date) : -stopwatch.elapsed(at: date)
        return left - left.rounded(.down) + 0.005
    }

    private func finish() {
        guard countdown.finishIfDue(at: Date()) else { return }
        reschedule()
        if !isVisible { announceEnd() }
        if preferences.values.timerSound { sound?.play() }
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
        guard frozen == nil, let data = try? JSONEncoder().encode(countdown) else { return }
        defaults?.set(data, forKey: Self.storageKey)
    }
}
