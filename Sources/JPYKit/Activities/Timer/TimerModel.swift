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
    /// What the next round is on, as typed. Kept until the timer is dismissed, so the round after a break goes on with it.
    var name = ""
    /// The line for the name is open.
    var isNaming = false
    private(set) var countdown = Countdown() { didSet { if countdown != oldValue { save() } } }
    private(set) var stopwatch = Stopwatch()
    private(set) var focusLog = FocusLog() { didSet { if focusLog != oldValue { save() } } }
    /// Refreshed when the shown second changes, for display only.
    private(set) var now = Date()
    /// The closed notch announces the end for a minute, or until the timer is seen.
    private(set) var announcesEnd = false
    /// When it ended, if that was noticed too late for the sound and the announcement.
    private(set) var missedEnd: Date?
    /// Says that without a sound, once somebody can see it.
    @ObservationIgnored var warn: (HUDEvent) -> Void = { _ in }

    static let presets = [1, 5, 10, 15, 25, 30, 60]
    static let fewPresets = [5, 15, 30]
    static let announcement: TimeInterval = 60
    static let extra: TimeInterval = 5 * 60
    static let storageKey = "timer.countdown"
    nonisolated static let focusKey = "timer.focus"

    let keeper: RoundKeeper
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored let preferences: Preferences
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let clock: @MainActor () -> Date
    @ObservationIgnored private var frozen: Date?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var hush: Task<Void, Never>?
    @ObservationIgnored private var clockObserver: NSObjectProtocol?
    @ObservationIgnored private var sleepObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var sound: NSSound?
    /// Replaces the end sound in tests.
    @ObservationIgnored private let ring: ((String) -> Void)?
    @ObservationIgnored private var watch: ChoiceWatch<[Bool]>?

    init(preferences: Preferences, defaults: UserDefaults? = .standard, clock: @escaping @MainActor () -> Date = { Date() },
         ring: ((String) -> Void)? = nil, calendar: any RoundCalendar = EventReader()) {
        keeper = RoundKeeper(calendar)
        self.ring = ring
        self.preferences = preferences
        self.clock = clock
        self.defaults = defaults
    }

    var compact: CompactItem? {
        if countdown.isRunning {
            let left = "\(TimerFormat.spoken(countdown.secondsLeft(at: now))) left"
            return item(closedText, symbol: "timer", progress: countdown.fractionLeft(at: now), leading: options.closedText == .nameAndTime ? countdown.name : nil,
                        spoken: countdown.name.map { "\($0), \(left)" } ?? left)
        }
        if case .paused = countdown.phase {
            return CompactItem(activity: .timer, symbol: "pause.fill", tint: Theme.secondary, text: TimerFormat.clock(countdown.secondsLeft(at: now)),
                               spoken: "Paused, \(TimerFormat.spoken(countdown.secondsLeft(at: now))) left")
        }
        if announcesEnd { return item("Done", symbol: "bell.fill", leading: endedName) }
        if stopwatch.isRunning {
            let seconds = Int(stopwatch.elapsed(at: now))
            return item(TimerFormat.clock(seconds), symbol: "stopwatch.fill", spoken: "Stopwatch, \(TimerFormat.spoken(seconds))")
        }
        return nil
    }

    private var closedText: String {
        guard case .running(let end) = countdown.phase, options.closedText == .endTime else { return TimerFormat.clock(countdown.secondsLeft(at: now)) }
        return end.formatted(date: .omitted, time: .shortened)
    }

    private func item(_ text: String, symbol: String, progress: Double? = nil, leading: String? = nil, spoken: String? = nil) -> CompactItem {
        CompactItem(activity: .timer, symbol: symbol, tint: Theme.orange, text: text, progress: progress, leading: leading.map { NextEvent.short($0) }, spoken: spoken)
    }

    /// Of the round that has just ended.
    var endedName: String? { countdown.session?.isFocus == true ? RoundName.clean(name) : nil }

    func start() {
        guard clockObserver == nil else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        sleepObservers = [
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.macWillSleep() }
            },
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.macDidWake() }
            },
        ]
        clockObserver = NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.clockChanged() }
        }
        // Both are read first, since setting one saves both.
        let (log, countdown): (FocusLog?, Countdown?) = (saved(Self.focusKey), saved(Self.storageKey))
        if let log { focusLog = log }
        if let countdown {
            self.countdown = countdown
            isFocusing = countdown.session != nil
            name = countdown.name ?? ""
        }
        // Ended while jpy was closed.
        finish()
        // Asleep when jpy last ran, or saved before focus was counted.
        macDidWake()
        reschedule()
        writeRounds()
        watch = ChoiceWatch { [preferences] in
            [preferences.followsWhileClosed(.timer), preferences.values.timerOptions.closedText == .endTime]
        } onChange: { [weak self] _ in self?.planRefresh() }
    }

    func stop() {
        watch = nil
        setVisible(false)
        [ending, refresh, hush].forEach { $0?.cancel() }
        refresh = nil
        announcesEnd = false
        sound?.stop()
        clockObserver.map(NotificationCenter.default.removeObserver)
        clockObserver = nil
        sleepObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        sleepObservers = []
    }

    private func saved<Value: Decodable>(_ key: String) -> Value? {
        // A number near the largest one would stop the app wherever it becomes whole seconds.
        defaults?.data(forKey: key).flatMap { data in
            (try? JSONSerialization.jsonObject(with: data)).map(Preferences.isReasonable) == true ? try? JSONDecoder().decode(Value.self, from: data) : nil
        }
    }

    /// What was saved last, also while the model does not run. A round that is not in the calendar yet is unfinished too.
    var wasRunning: Bool { (saved(Self.storageKey) as Countdown?).map { $0.isRunning || $0.unwritten != nil } == true }

    func macWillSleep() {
        countFocus(until: clock())
        countdown.sleep(at: clock())
    }

    func macDidWake() { countdown.wake(at: clock()) }

    private func countFocus(until date: Date) {
        if let focus = countdown.takeFocus(at: date) { focusLog.add(from: focus.start, to: focus.end) }
    }

    /// Ends and refreshes are planned from the old time, so plan them again.
    func clockChanged() {
        if countdown.isRunning, countdown.remaining(at: clock()) == 0 { finish() } else { reschedule() }
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            announcesEnd = false
            hush?.cancel()
            now = instant(clock())
        }
        planRefresh()
    }

    func loadDemo() {
        let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
        frozen = date
        now = date
        countdown = Countdown(duration: 1500, phase: .running(end: date.addingTimeInterval(1104)))
        (1...3).forEach { _ in focusLog.addRound(at: date) }
        for (daysAgo, minutes) in [(0, 75), (1, 110), (2, 50), (4, 130), (5, 25), (7, 90), (8, 60), (10, 120), (11, 45)] {
            let start = WallDay(date, in: .current).adding(-daysAgo).start(in: .current)
            focusLog.add(from: start, to: start.addingTimeInterval(Double(minutes * 60)))
        }
    }

    /// For renders.
    func showDemoRound(_ session: FocusSession?, on name: String? = nil, secondsLeft: Double = 272) {
        countdown = Countdown(phase: .running(end: now.addingTimeInterval(secondsLeft)), session: session, name: name)
        isFocusing = session != nil
    }

    /// A round or break that has just ended, for renders.
    func showDemoEnd(of session: FocusSession?, on name: String = "") {
        self.name = name
        countdown = Countdown(phase: .finished(at: now), session: session)
        announcesEnd = true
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
    /// From Search or a task. nil is the length that is set.
    func startFocus(minutes: Int?, on name: String?) {
        self.name = name ?? ""
        mode = .timer
        run(.focus(minutes: minutes ?? focusMinutes))
    }
    func startBreak() { run(nextBreak) }
    /// Runs the same thing again from the top.
    func restartTimer() { run(countdown.session) }
    func pauseTimer() { change { $0.pause(at: $1) } }
    func resumeTimer() { change { $0.resume(at: $1) } }
    func extendTimer() {
        guard canExtend else { return }
        change { $0.extend(by: Self.extra, at: $1) }
    }
    /// A round that ended is in the log, so it cannot go on.
    var canExtend: Bool { countdown.isUnderway || countdown.session?.isFocus != true }
    func startTimer(minutes: Int) {
        setDuration(minutes * 60)
        startTimer()
    }
    func startFocus(_ preset: FocusPreset) {
        use(preset)
        startFocus()
    }
    func cancelTimer() {
        (name, keeper.failure) = ("", nil)
        change { countdown, _ in
            (countdown.phase, countdown.session, countdown.uncounted, countdown.name, countdown.length) = (.idle, nil, nil, nil, nil)
        }
    }

    func escape() -> Bool {
        defer { isNaming = false }
        return isNaming
    }

    /// What to offer beside the camera once a round or a break has ended.
    var nextRound: FocusSession? {
        guard announcesEnd, let ended = countdown.session else { return nil }
        return ended.isFocus ? nextBreak : .focus(minutes: focusMinutes)
    }

    private var nextBreak: FocusSession { .rest(minutes: isLongBreakNext ? options.longBreakMinutes : preferences.values.breakMinutes) }

    private func run(_ session: FocusSession?) {
        let isFocus = session?.isFocus == true
        if session == nil { name = "" }
        if isFocus { keeper.failure = nil }
        isNaming = false
        change {
            ($0.session, $0.name) = (session, isFocus ? RoundName.clean(name) : nil)
            $0.start(at: $1)
        }
    }

    // MARK: Focus

    var options: TimerOptions { preferences.values.timerOptions }
    var roundsToday: Int { focusLog.rounds(on: now) }
    var secondsToday: Int { focusLog.seconds(on: WallDay(now, in: .current)) }
    /// nil until there is focus to show.
    var week: FocusWeek? {
        let week = FocusWeek(focusLog, today: WallDay(now, in: .current), firstWeekday: Calendar.current.firstWeekday)
        return week.total + week.lastTotal >= 60 ? week : nil
    }
    var isLongBreakNext: Bool { options.isLongBreak(after: roundsToday) }
    /// "Round 2 of 4", as long as a long break waits at the end.
    var roundName: String? {
        guard options.longBreakEvery > 0 else { return nil }
        return "Round \(roundsToday % options.longBreakEvery + 1) of \(options.longBreakEvery)"
    }
    /// Seconds in the focus length the tape sets.
    var focusLength: Int { (setsBreak ? preferences.values.breakMinutes : preferences.values.focusMinutes) * 60 }
    var focusMinutes: Int { preferences.values.focusMinutes }
    var breakMinutes: Int { preferences.values.breakMinutes }

    /// The preset the two lengths match, if any.
    var preset: FocusPreset? { options.presets.first { $0.focus == focusMinutes && $0.rest == breakMinutes } }

    func use(_ preset: FocusPreset) {
        preferences.values.focusMinutes = preset.focus
        preferences.values.breakMinutes = preset.rest
    }

    func setFocusLength(_ seconds: Int) {
        let minutes = min(max(seconds, FocusSession.limits.lowerBound), FocusSession.limits.upperBound) / 60
        if setsBreak { preferences.values.breakMinutes = minutes } else { preferences.values.focusMinutes = minutes }
    }

    private func change(_ edit: (inout Countdown, Date) -> Void) {
        announcesEnd = false
        missedEnd = nil
        sound?.stop()
        let date = instant(clock())
        // A round that is cut short counts for as long as it lasted.
        countFocus(until: date)
        edit(&countdown, date)
        reschedule()
    }

    // MARK: Stopwatch

    func startStopwatch() {
        stopwatch.start(at: instant(clock()))
        reschedule()
    }

    func pauseStopwatch() {
        stopwatch.pause(at: instant(clock()))
        reschedule()
    }

    func resetStopwatch() {
        stopwatch = Stopwatch()
        reschedule()
    }

    // MARK: Scheduling

    private func reschedule() {
        ending?.cancel()
        now = instant(clock())
        planRefresh()
        guard frozen == nil else { return }
        if countdown.isRunning {
            ending = Task { [weak self] in
                // App Nap would otherwise delay the end.
                let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Timer running")
                defer { ProcessInfo.processInfo.endActivity(activity) }
                // Loops because a clock change can move the end after the sleep began.
                while let left = self.map({ $0.countdown.remaining(at: $0.clock()) }), left > 0 {
                    try? await Task.sleep(for: .seconds(left), tolerance: .zero)
                    if Task.isCancelled { return }
                }
                self?.finish()
            }
        }
    }

    var isTicking: Bool { refresh != nil }

    /// Only for display. The end is planned on its own.
    private func planRefresh() {
        refresh?.cancel()
        refresh = nil
        guard frozen == nil, isVisible || preferences.followsWhileClosed(.timer) else { return }
        now = clock()
        if countdown.isRunning || stopwatch.isRunning {
            refresh = Task { [weak self] in
                while let wait = self?.untilNextSecond() {
                    try? await Task.sleep(for: .seconds(wait), tolerance: .milliseconds(20))
                    if Task.isCancelled { return }
                    self.map { $0.now = $0.clock() }
                }
            }
        }
    }

    private func untilNextSecond() -> TimeInterval {
        // An end time stands still, so only the ring moves.
        if !isVisible, countdown.isRunning, options.closedText == .endTime { return 15 }
        let date = clock()
        return DisplayTick.wait(countdown.isRunning ? countdown.remaining(at: date) : -stopwatch.elapsed(at: date))
    }

    private func finish() {
        guard finishIfDue(), case .finished(let end) = countdown.phase else { return }
        reschedule()
        writeRounds()
        // Asleep or not running at the end. A sound so late would only confuse.
        guard clock().timeIntervalSince(end) <= Self.announcement else {
            missedEnd = end
            return sayEnd(at: end, of: endedName ?? countdown.session.map { $0.isFocus ? "Focus" : "Break" } ?? "Timer")
        }
        if preferences.values.timerSound { playEndSound() }
        if startsBreakNow {
            if let endedName { sayEnd(at: end, of: endedName) }
            // Not through `run`, which would cut the sound off.
            countdown.session = nextBreak
            countdown.start(at: clock())
            return reschedule()
        }
        if !isVisible { announceEnd() }
    }

    private func sayEnd(at end: Date, of name: String) {
        guard !isVisible else { return }
        warn(HUDEvent(kind: .limit, symbol: "bell.fill", tint: Theme.orange, level: nil, text: "Ended \(label(end))", leading: NextEvent.short(name)))
    }

    func playEndSound() {
        guard frozen == nil else { return }
        if let ring { return ring(options.endSound) }
        sound?.stop()
        sound = NSSound(named: options.endSound) ?? NSSound(named: "Glass")
        sound?.play()
    }

    /// With the day unless it is today.
    func label(_ date: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private var startsBreakNow: Bool { options.startsBreaks && countdown.session?.isFocus == true }

    private func finishIfDue() -> Bool {
        let date = clock()
        guard case .running(let end) = countdown.phase, end <= date else { return false }
        // The end can come before the news that the Mac woke.
        if countdown.asleepSince != nil { macDidWake() }
        countFocus(until: date)
        // One change, so the end and what is left to write are saved together.
        var ended = countdown
        _ = ended.finishIfDue(at: date)
        if options.keepsRounds, let round = ended.finishedRound { ended.unwritten = (ended.unwritten ?? []) + [round] }
        ended.name = nil
        countdown = ended
        if ended.isRound { focusLog.addRound(at: end) }
        return true
    }

    // MARK: Calendar

    /// A round is on its way to the calendar.
    var isWriting: Bool { countdown.unwritten != nil }
    private var isStarted: Bool { clockObserver != nil }

    /// One after another, and each only once: what the calendar refused is not tried again.
    private func writeRounds() {
        guard writing == nil, isStarted, let round = countdown.unwritten?.first else { return }
        guard options.keepsRounds else { return countdown.unwritten = nil }
        countdown.unwritten?[0].isSent = true
        // A crash from here on must find that it was sent.
        defaults?.synchronize()
        writing = Task { [weak self, keeper, id = options.roundCalendar] in
            let failure = await keeper.keep(round, in: id)
            self?.wrote(failure)
        }
    }

    private func wrote(_ failure: RoundFailure?) {
        writing = nil
        // Quitting, or everything was erased meanwhile. Saving now would bring the round back.
        guard isStarted, let unwritten = countdown.unwritten else { return }
        keeper.failure = failure
        countdown.unwritten = unwritten.count > 1 ? Array(unwritten.dropFirst()) : nil
        writeRounds()
    }

    private func announceEnd() {
        guard case .finished(let end) = countdown.phase else { return }
        let quiet = end + Self.announcement
        guard clock() < quiet else { return }
        announcesEnd = true
        hush?.cancel()
        hush = Task { [weak self] in
            while let left = self.map({ quiet.timeIntervalSince($0.clock()) }), left > 0 {
                try? await Task.sleep(for: .seconds(left))
                if Task.isCancelled { return }
            }
            self?.announcesEnd = false
        }
    }

    private func save() {
        guard frozen == nil, let defaults else { return }
        if let data = try? JSONEncoder().encode(countdown) { defaults.set(data, forKey: Self.storageKey) }
        if let data = try? JSONEncoder().encode(focusLog) { defaults.set(data, forKey: Self.focusKey) }
    }
}
