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
    /// More timers beside it. Empty for nearly everybody.
    private(set) var others: [SideTimer] = [] { didSet { if others != oldValue { saveOthers() } } }
    /// The one the tile shows and its buttons work on.
    private(set) var place = TimerPlace.main { didSet { if place != oldValue { isNaming = false } } }
    /// The length of one more, while it is being set.
    private var draft = Countdown()
    /// The name of a running timer, as typed.
    var label = ""
    private(set) var stopwatch = Stopwatch()
    private(set) var focusLog = FocusLog() { didSet { if focusLog != oldValue { save() } } }
    /// Refreshed when the shown second changes, for display only.
    private(set) var now = Date()
    /// The one whose end the closed notch announces, for a minute or until it is seen.
    private(set) var ended: TimerPlace?
    var announcesEnd: Bool { ended != nil }
    /// When it ended, if that was noticed too late for the sound and the announcement.
    private(set) var missedEnd: Date?
    /// Says that without a sound, once somebody can see it.
    @ObservationIgnored var warn: (HUDEvent) -> Void = { _ in }

    static let presets = [1, 5, 10, 15, 25, 30, 60]
    static let fewPresets = [5, 15, 30]
    static let announcement: TimeInterval = 60
    static let extra: TimeInterval = 5 * 60
    /// Plain timers at once. A focus round comes on top.
    nonisolated static let limit = 4
    static let storageKey = "timer.countdown"
    static let othersKey = "timer.others"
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
        if let ended {
            var done = item("Done", symbol: "bell.fill", leading: endedName(run(at: ended)))
            done.needsAttention = true
            return done
        }
        if let next = running.first {
            let run = run(at: next), left = "\(TimerFormat.spoken(run.secondsLeft(at: now))) left", more = running.count - 1
            // With several, a time alone does not say which one it is.
            let shown = options.closedText == .nameAndTime || more > 0 ? run.name : nil
            return item(closedText(run), symbol: "timer", progress: run.fractionLeft(at: now), leading: shown,
                        spoken: [run.name, left, more > 0 ? "\(more) more running" : nil].compactMap { $0 }.joined(separator: ", "))
        }
        if let paused = underway.first {
            let left = run(at: paused).secondsLeft(at: now)
            return CompactItem(activity: .timer, symbol: "pause.fill", tint: Theme.secondary, text: TimerFormat.clock(left), spoken: "Paused, \(TimerFormat.spoken(left)) left")
        }
        if stopwatch.isRunning {
            let seconds = Int(stopwatch.elapsed(at: now))
            return item(TimerFormat.clock(seconds), symbol: "stopwatch.fill", spoken: "Stopwatch, \(TimerFormat.spoken(seconds))")
        }
        return nil
    }

    private func closedText(_ run: Countdown) -> String {
        guard case .running(let end) = run.phase, options.closedText == .endTime else { return TimerFormat.clock(run.secondsLeft(at: now)) }
        return end.formatted(date: .omitted, time: .shortened)
    }

    private func item(_ text: String, symbol: String, progress: Double? = nil, leading: String? = nil, spoken: String? = nil) -> CompactItem {
        CompactItem(activity: .timer, symbol: symbol, tint: Theme.orange, text: text, progress: progress, leading: leading.map { NextEvent.short($0) }, spoken: spoken)
    }

    /// Of the one that ended last, or else of the one on the tile.
    var endedName: String? { endedName(run(at: ended ?? place)) }

    /// A round lets go of its name when it ends, but the next one goes on with it.
    private func endedName(_ run: Countdown) -> String? { run.session == nil ? run.name : run.session?.isFocus == true ? RoundName.clean(name) : nil }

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
            name = isFocusing ? countdown.name ?? "" : ""
        }
        others = Array(((saved(Self.othersKey) as [SideTimer]?) ?? []).filter { $0.run.phase != .idle && $0.run.session == nil }.prefix(Self.limit))
        place = front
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
        ended = nil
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
    var wasRunning: Bool {
        (saved(Self.storageKey) as Countdown?).map { $0.isRunning || $0.unwritten != nil } == true
            || (saved(Self.othersKey) as [SideTimer]?)?.contains { $0.run.isRunning } == true
    }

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
        if untilNextEnd == 0 { finish() } else { reschedule() }
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            place = front
            ended = nil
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
        countdown = Countdown(phase: .finished(at: now), session: session, name: session == nil ? RoundName.clean(name) : nil)
        ended = .main
    }

    /// Beside the sample timer, for renders. The seconds left are what is not over yet.
    func showDemoOthers(_ others: [(name: String?, minutes: Int, left: Double)], shows place: Int? = nil) {
        self.others = others.map { SideTimer(run: Countdown(duration: $0.minutes * 60, phase: $0.left > 0 ? .running(end: now.addingTimeInterval($0.left)) : .finished(at: now), name: $0.name)) }
        self.place = place.map { .side(self.others[$0].id) } ?? .main
    }

    /// Fixed in demo mode, so live views stay still.
    func instant(_ date: Date) -> Date { frozen ?? date }

    // MARK: Several timers

    /// The one on the tile.
    var shown: Countdown { run(at: place) }

    func run(at place: TimerPlace) -> Countdown {
        switch place {
        case .main: countdown
        case .new: draft
        case .side(let id): others.first { $0.id == id }?.run ?? countdown
        }
    }

    /// Everything that was started and not dismissed, in a fixed order, so nothing moves under the pointer.
    private var started: [TimerPlace] { ([.main] + others.map { .side($0.id) }).filter { run(at: $0).phase != .idle } }
    /// What the tile lists under the one it shows.
    var beside: [TimerPlace] { started.filter { $0 != place } }
    /// Running, the one that ends next first.
    private var running: [TimerPlace] {
        started.compactMap { place in if case .running(let end) = run(at: place).phase { (place, end) } else { nil } }.sorted { $0.1 < $1.1 }.map(\.0)
    }
    /// With the paused ones after them.
    private var underway: [TimerPlace] { running + started.filter { if case .paused = run(at: $0).phase { true } else { false } } }
    private var front: TimerPlace { ended ?? underway.first ?? started.first ?? .main }

    var isRunning: Bool { countdown.isRunning || others.contains { $0.run.isRunning } }
    private var isRoundUnderway: Bool { countdown.isUnderway && countdown.session != nil }
    var hasRoom: Bool { underway.count { run(at: $0).session == nil } < Self.limit }
    /// Setting the length of one more while others run.
    var isAdding: Bool { shown.phase == .idle && !beside.isEmpty }
    /// One round at a time, so while one runs the tile only sets plain timers.
    var offersRound: Bool { place != .new || !isRoundUnderway }
    var setsRound: Bool { isFocusing && offersRound }

    var listed: [ListedTimer] {
        underway.map { place in
            let run = run(at: place), date = instant(clock()), left = "\(TimerFormat.clock(run.secondsLeft(at: date))) left"
            return ListedTimer(place: place, name: run.name, kind: run.session.map { $0.isFocus ? "focus round" : "break" } ?? "\(TimerFormat.length(run.duration)) timer",
                               left: run.isRunning ? left : "Paused, \(left)")
        }
    }

    func show(_ place: TimerPlace) {
        self.place = place
        now = instant(clock())
        planRefresh()
    }

    /// Opens the tape for one more.
    func add() {
        mode = .timer
        draft = Countdown(duration: countdown.duration)
        show(countdown.phase == .idle ? .main : .new)
    }

    /// Beside what runs, in place of what is over. False when there are as many as jpy keeps.
    @discardableResult
    func addTimer(_ seconds: Int, name: String? = nil) -> Bool {
        guard hasRoom else { return false }
        mode = .timer
        others.removeAll { !$0.run.isUnderway }
        if countdown.isUnderway {
            let timer = SideTimer(run: Countdown(duration: min(max(seconds, 0), Countdown.longest), name: name.flatMap(RoundName.clean)))
            others.append(timer)
            place = .side(timer.id)
            change { $0.start(at: $1) }
        } else {
            clearMain()
            place = .main
            setDuration(seconds)
            run(nil, name: name.flatMap(RoundName.clean))
        }
        return true
    }

    func stop(_ place: TimerPlace) {
        guard started.contains(place) else { return }
        self.place = place
        cancelTimer()
    }

    func stopAll() {
        others = []
        place = .main
        cancelTimer()
    }

    /// The end that is announced has been seen.
    func dismissEnd() { ended.map(stop) }

    func startNaming() { (label, isNaming) = (shown.name ?? "", true) }

    func saveName() {
        edit(place) { $0.name = RoundName.clean(label) }
        isNaming = false
    }

    private func edit(_ place: TimerPlace, _ body: (inout Countdown) -> Void) {
        if case .side(let id) = place {
            guard let index = others.firstIndex(where: { $0.id == id }) else { return }
            body(&others[index].run)
        } else {
            body(&countdown)
        }
    }

    /// Makes room for a round, which only runs in the main place.
    private func setAside() {
        guard countdown.isUnderway, countdown.session == nil else { return }
        var run = countdown
        run.unwritten = nil
        others = others.filter(\.run.isUnderway) + [SideTimer(run: run)]
    }

    // MARK: Timer

    func setDuration(_ seconds: Int) {
        guard shown.phase == .idle else { return }
        let seconds = min(max(seconds, 0), Countdown.longest)
        if place == .new { draft.duration = seconds } else { countdown.duration = seconds }
    }

    func startTimer() { if place == .new { addTimer(draft.duration) } else { run(nil) } }
    func startFocus() { run(.focus(minutes: preferences.values.focusMinutes)) }
    /// From Search or a task. nil is the length that is set.
    func startFocus(minutes: Int?, on name: String?) {
        self.name = name ?? ""
        mode = .timer
        run(.focus(minutes: minutes ?? focusMinutes))
    }
    func startBreak() { run(nextBreak) }
    /// Runs the same thing again from the top.
    func restartTimer() {
        guard place == .main else { return change { $0.start(at: $1) } }
        run(countdown.session, name: countdown.name)
    }
    func pauseTimer() { change { $0.pause(at: $1) } }
    func resumeTimer() { change { $0.resume(at: $1) } }
    func extendTimer() {
        guard canExtend else { return }
        change { $0.extend(by: Self.extra, at: $1) }
    }
    /// A round that ended is in the log, so it cannot go on.
    var canExtend: Bool { shown.isUnderway || shown.session?.isFocus != true }
    func startTimer(minutes: Int) {
        setDuration(minutes * 60)
        startTimer()
    }
    func startFocus(_ preset: FocusPreset) {
        use(preset)
        startFocus()
    }
    func cancelTimer() {
        if case .side(let id) = place {
            change { _, _ in }
            others.removeAll { $0.id == id }
            reschedule()
        } else {
            clearMain()
        }
        show(front)
    }

    private func clearMain() {
        (name, keeper.failure, place) = ("", nil, .main)
        change { countdown, _ in
            (countdown.phase, countdown.session, countdown.uncounted, countdown.name, countdown.length) = (.idle, nil, nil, nil, nil)
        }
    }

    func escape() -> Bool {
        if isNaming { isNaming = false } else if isAdding { show(front) } else { return false }
        return true
    }

    /// What to offer beside the camera once a round or a break has ended.
    var nextRound: FocusSession? {
        guard ended == .main, let session = countdown.session else { return nil }
        return session.isFocus ? nextBreak : .focus(minutes: focusMinutes)
    }

    private var nextBreak: FocusSession { .rest(minutes: isLongBreakNext ? options.longBreakMinutes : preferences.values.breakMinutes) }

    /// In the main place. `own` is the name of a plain timer.
    private func run(_ session: FocusSession?, name own: String? = nil) {
        let isFocus = session?.isFocus == true
        if session == nil { name = "" }
        if isFocus {
            keeper.failure = nil
            setAside()
        }
        (isNaming, place) = (false, .main)
        change {
            ($0.session, $0.name) = (session, isFocus ? RoundName.clean(name) : session == nil ? own : nil)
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
        (ended, missedEnd) = (nil, nil)
        sound?.stop()
        let date = instant(clock())
        // A round that is cut short counts for as long as it lasted.
        if place == .main { countFocus(until: date) }
        self.edit(place) { edit(&$0, date) }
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
        if isRunning {
            ending = Task { [weak self] in
                // App Nap would otherwise delay the end.
                let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Timer running")
                defer { ProcessInfo.processInfo.endActivity(activity) }
                // Loops because a clock change can move the end after the sleep began.
                while let left = self?.untilNextEnd, left > 0 {
                    try? await Task.sleep(for: .seconds(left), tolerance: .zero)
                    if Task.isCancelled { return }
                }
                self?.finish()
            }
        }
    }

    /// nil when nothing runs.
    private var untilNextEnd: TimeInterval? { running.first.map { run(at: $0).remaining(at: clock()) } }

    var isTicking: Bool { refresh != nil }

    /// Only for display. The end is planned on its own.
    private func planRefresh() {
        refresh?.cancel()
        refresh = nil
        guard frozen == nil, isVisible || preferences.followsWhileClosed(.timer) else { return }
        now = clock()
        if isRunning || stopwatch.isRunning {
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
        if !isVisible, isRunning, options.closedText == .endTime { return 15 }
        let date = clock(), leader = isVisible && shown.isRunning ? place : running.first
        return DisplayTick.wait(leader.map { run(at: $0).remaining(at: date) } ?? -stopwatch.elapsed(at: date))
    }

    private func finish() {
        finishOthers()
        guard finishIfDue(), case .finished(let end) = countdown.phase else { return }
        reschedule()
        writeRounds()
        // Asleep or not running at the end. A sound so late would only confuse.
        guard clock().timeIntervalSince(end) <= Self.announcement else {
            missedEnd = end
            return sayEnd(at: end, of: endedName(countdown) ?? countdown.kind ?? "Timer")
        }
        if preferences.values.timerSound { playEndSound() }
        if startsBreakNow {
            if let name = endedName(countdown) { sayEnd(at: end, of: name) }
            // Not through `run`, which would cut the sound off.
            countdown.session = nextBreak
            countdown.start(at: clock())
            return reschedule()
        }
        announceEnd(of: .main, at: end)
    }

    /// The same for the timers beside it, which have no log, no calendar and no break.
    private func finishOthers() {
        let date = clock(), due = others.filter { $0.run.isRunning && $0.run.remaining(at: date) == 0 }
        guard !due.isEmpty else { return }
        var rings = false
        for timer in due {
            edit(.side(timer.id)) { _ = $0.finishIfDue(at: date) }
            guard case .finished(let end) = run(at: .side(timer.id)).phase else { continue }
            guard date.timeIntervalSince(end) <= Self.announcement else { sayEnd(at: end, of: timer.run.name ?? "Timer"); continue }
            rings = true
            announceEnd(of: .side(timer.id), at: end)
        }
        reschedule()
        if rings, preferences.values.timerSound { playEndSound() }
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
        if ended.session != nil { ended.name = nil }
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

    private func announceEnd(of place: TimerPlace, at end: Date) {
        let quiet = end + Self.announcement
        guard !isVisible, clock() < quiet else { return }
        ended = place
        hush?.cancel()
        hush = Task { [weak self] in
            while let left = self.map({ quiet.timeIntervalSince($0.clock()) }), left > 0 {
                try? await Task.sleep(for: .seconds(left))
                if Task.isCancelled { return }
            }
            self?.ended = nil
        }
    }

    private func saveOthers() {
        guard frozen == nil, let defaults else { return }
        if others.isEmpty { defaults.removeObject(forKey: Self.othersKey) } else if let data = try? JSONEncoder().encode(others) { defaults.set(data, forKey: Self.othersKey) }
    }

    private func save() {
        guard frozen == nil, let defaults else { return }
        if let data = try? JSONEncoder().encode(countdown) { defaults.set(data, forKey: Self.storageKey) }
        if let data = try? JSONEncoder().encode(focusLog) { defaults.set(data, forKey: Self.focusKey) }
    }
}
