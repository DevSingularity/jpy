import Foundation
import Testing
@testable import JPYKit

@Suite struct TimerTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func countdownFollowsDatesThroughPauseAndSleep() {
        var timer = Countdown(duration: 600)
        timer.start(at: t0)
        #expect(timer.secondsLeft(at: t0 + 90.4) == 510)
        timer.pause(at: t0 + 100)
        #expect(timer.secondsLeft(at: t0 + 9_000) == 500)
        timer.resume(at: t0 + 9_000)
        #expect(timer.fractionLeft(at: t0 + 9_200) == 0.5)
        let early = timer.finishIfDue(at: t0 + 9_499)
        #expect(!early)
        // A long sleep past the end still records when it really ended.
        let late = timer.finishIfDue(at: t0 + 50_000)
        #expect(late)
        #expect(timer.phase == .finished(at: t0 + 9_500))
    }

    @Test func emptyTimerDoesNotStart() {
        var timer = Countdown(duration: 0)
        timer.start(at: t0)
        #expect(timer.phase == .idle)
    }

    @Test func stopwatchKeepsTimeAcrossPauses() {
        var watch = Stopwatch()
        watch.start(at: t0)
        watch.pause(at: t0 + 5.25)
        #expect(watch.elapsed(at: t0 + 100) == 5.25)
        watch.start(at: t0 + 100)
        #expect(watch.elapsed(at: t0 + 101) == 6.25)
        #expect(TimerFormat.tenth(6.25) == ".2")
    }

    @Test func clockText() {
        #expect(TimerFormat.clock(1499) == "24:59")
        #expect(TimerFormat.clock(3899) == "1:04:59")
        #expect(TimerFormat.clock(5) == "0:05")
    }

    @Test func tapeTracksThePointerAndSnaps() {
        let tape = TapeScale(unit: .minute)
        // 5:30, dragged 2.4 minutes to the left.
        let position = tape.position(from: 330, draggedBy: -2.4 * tape.spacing)
        #expect(abs(position - 7.9) < 0.0001)
        #expect(tape.snapped(position, keeping: 330) == 450)
        #expect(tape.snapped(59.9, keeping: 300) == 3600)
    }

    @Test func tapeStopsAtBothEnds() {
        for unit in TimerUnit.allCases {
            let tape = TapeScale(unit: unit)
            #expect(tape.position(from: 330, draggedBy: 1e9) == 0)
            let far = tape.position(from: Countdown.longest, draggedBy: -1e9)
            #expect(tape.snapped(far, keeping: Countdown.longest) == Countdown.longest)
        }
        let stops = Set((600..<660).map { TapeScale(unit: .minute).stop(near: Double($0) / 60) })
        #expect(stops.count == 21, "drawn every three seconds, not every second")
        #expect(TapeScale(unit: .hour).stepped(Countdown.longest, by: 1) == Countdown.longest)
        #expect(TapeScale(unit: .minute).stepped(30, by: -1) == 30)
    }

    @MainActor @Test func aSavedTimerWithAnAbsurdNumberIsLeftOut() throws {
        for phase in [#"{"paused":{"remaining":1e300}}"#, #"{"running":{"end":1e300}}"#] {
            let defaults = MemoryDefaults()
            defaults.set(Data(#"{"duration":300,"phase":\#(phase)}"#.utf8), forKey: TimerModel.storageKey)
            #expect((try? JSONDecoder().decode(Countdown.self, from: defaults.data(forKey: TimerModel.storageKey)!)) != nil, "It is a timer as jpy writes it")
            let model = TimerModel(preferences: Preferences(defaults: nil), defaults: defaults)
            model.start()
            #expect(model.countdown.phase == .idle)
            model.stop()
        }
    }

    @Test func tapeLabelsRollOver() {
        #expect(TapeScale(unit: .minute).label(at: 60) == "1h")
        #expect(TapeScale(unit: .minute).label(at: 65) == "5")
        #expect(TapeScale(unit: .second).label(at: 120) == "2m")
        #expect(TapeScale(unit: .hour).label(at: 0) == "0")
    }

    @MainActor @Test func runningTimerSurvivesRelaunch() {
        let defaults = MemoryDefaults()
        let first = TimerModel(preferences: Preferences(defaults: nil), defaults: defaults)
        first.setDuration(1500)
        first.startTimer()
        first.startStopwatch()
        first.mode = .stopwatch
        #expect(first.countdown.isRunning && first.stopwatch.isRunning)

        let second = TimerModel(preferences: Preferences(defaults: nil), defaults: defaults)
        second.start()
        #expect(second.countdown == first.countdown)
        #expect(second.compact?.text == "25:00")
        second.pauseTimer()
        #expect(second.compact?.symbol == "pause.fill")
        second.cancelTimer()
        #expect(second.compact == nil)
    }

    @MainActor @Test func endWhileClosedIsAnnouncedOnlyWhenRecent() throws {
        func relaunch(endedAgo: TimeInterval) throws -> TimerModel {
            let defaults = MemoryDefaults()
            let saved = Countdown(duration: 60, phase: .running(end: Date() - endedAgo))
            defaults.set(try JSONEncoder().encode(saved), forKey: TimerModel.storageKey)
            let model = TimerModel(preferences: quiet(), defaults: defaults)
            model.start()
            return model
        }
        let recent = try relaunch(endedAgo: 5)
        #expect(recent.compact?.text == "Done")
        recent.setVisible(true)
        #expect(recent.compact == nil)
        #expect(try relaunch(endedAgo: 600).compact == nil)
    }

    /// Asleep or not running at the end, jpy notices it `late` seconds after.
    @MainActor private func noticed(late: TimeInterval, restarts: Bool, _ session: FocusSession? = nil) throws -> (model: TimerModel, end: Date, rung: Int, said: [HUDEvent]) {
        let defaults = MemoryDefaults(), time = TestClock(), end = restarts ? time.now - late : time.now + 60
        var rung = 0, said: [HUDEvent] = []
        let preferences = Preferences(defaults: nil)
        preferences.values.timerOptions.startsBreaks = false
        let model = TimerModel(preferences: preferences, defaults: defaults, clock: { time.now }, ring: { _ in rung += 1 })
        model.warn = { said.append($0) }
        defaults.set(try JSONEncoder().encode(Countdown(duration: 60, phase: .running(end: end), session: session)), forKey: TimerModel.storageKey)
        model.start()
        if !restarts {
            model.macWillSleep()
            time.now = end + late
            model.macDidWake()
            model.clockChanged()
        }
        return (model, end, rung, said)
    }

    @MainActor @Test(arguments: [true, false]) func anEndNobodyHeardIsShownWithoutSound(restarts: Bool) throws {
        for (session, name) in [(nil, "Timer"), (.focus(minutes: 25), "Focus"), (.rest(minutes: 5), "Break")] as [(FocusSession?, String)] {
            let (model, end, rung, said) = try noticed(late: 61, restarts: restarts, session)
            #expect(rung == 0 && said.map(\.leading) == [name] && said.map(\.text) == ["Ended \(model.label(end))"])
            #expect(model.missedEnd == end && !model.announcesEnd && model.compact == nil, "Said once, by the alert")
            model.startTimer()
            #expect(model.missedEnd == nil)
            model.stop()
        }
    }

    @MainActor @Test(arguments: [true, false]) func anEndWithinTheLastMinuteSoundsAsUsual(restarts: Bool) throws {
        let (model, _, rung, said) = try noticed(late: 50, restarts: restarts)
        #expect(rung == 1 && said.isEmpty && model.missedEnd == nil && model.compact?.text == "Done")
        model.stop()
    }

    @MainActor @Test func anEndOnAnotherDaySaysWhichDay() throws {
        let (model, end, _, _) = try noticed(late: 3 * 86_400, restarts: true)
        #expect(model.label(end) == end.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
        #expect(model.label(model.now) == model.now.formatted(date: .omitted, time: .shortened))
        model.stop()
    }

    @MainActor @Test func timerFinishesOnTime() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.timerSound = false
        let time = TestClock(), model = TimerModel(preferences: preferences, defaults: nil, clock: { time.now })
        model.setDuration(1)
        model.startTimer()
        time.now += 1
        try await eventually("finishes") { model.compact?.text == "Done" }
        model.startTimer()
        #expect(model.countdown.isRunning && !model.announcesEnd)
        model.cancelTimer()
    }

    @MainActor @Test func demoNeverSaves() {
        let defaults = MemoryDefaults()
        let model = TimerModel(preferences: Preferences(defaults: nil), defaults: defaults)
        model.loadDemo()
        model.pauseTimer()
        #expect(defaults.stored.isEmpty)
    }

    @Test func displayNeverSpins() {
        #expect(abs(DisplayTick.wait(10.4) - 0.405) < 0.0001)
        // Stuck at zero after a clock change, or exactly on a second.
        #expect(DisplayTick.wait(0) > 1)
        #expect(DisplayTick.wait(-3) > 1)
        #expect(abs(DisplayTick.wait(-1.25) - 0.755) < 0.0001)
    }

    @MainActor @Test func endAlreadyPastFinishesOnClockChange() throws {
        let defaults = MemoryDefaults(), time = TestClock()
        let model = TimerModel(preferences: quiet(), defaults: defaults, clock: { time.now })
        defaults.set(try JSONEncoder().encode(Countdown(duration: 60, phase: .running(end: time.now + 60))), forKey: TimerModel.storageKey)
        model.start()
        #expect(model.countdown.isRunning)
        time.now += 61
        model.clockChanged()
        #expect(model.compact?.text == "Done")
        model.stop()
        #expect(model.compact == nil)
    }

    @MainActor @Test func finishedStateClearsAfterAMinute() async throws {
        let defaults = MemoryDefaults(), time = TestClock()
        let ended = time.now - (TimerModel.announcement - 0.3)
        defaults.set(try JSONEncoder().encode(Countdown(duration: 60, phase: .running(end: ended))), forKey: TimerModel.storageKey)
        let model = TimerModel(preferences: quiet(), defaults: defaults, clock: { time.now })
        model.start()
        #expect(model.compact?.text == "Done")
        time.now += 1
        try await eventually("clears") { model.compact == nil }
    }

    @MainActor private func quiet() -> Preferences {
        let preferences = Preferences(defaults: nil)
        preferences.values.timerSound = false
        return preferences
    }

    @Test func focusTapeStaysInItsLimits() {
        let tape = TapeScale(unit: .minute, limits: FocusSession.limits)
        #expect(tape.snapped(tape.position(from: 1500, draggedBy: 1e9), keeping: 1500) == 60)
        #expect(tape.snapped(tape.position(from: 1500, draggedBy: -1e9), keeping: 1500) == 3 * 3600)
        #expect(tape.stepped(60, by: -1) == 60)
    }

    @Test func roundsStartOverEachDay() {
        var log = FocusLog()
        log.addRound(at: t0)
        log.addRound(at: t0)
        #expect(log.rounds(on: t0) == 2)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: t0)!
        #expect(log.rounds(on: tomorrow) == 0)
        log.addRound(at: tomorrow)
        #expect(log.rounds(on: tomorrow) == 1)
    }

    @Test func timersSavedBeforeFocusStillLoad() throws {
        let saved = try JSONEncoder().encode(Countdown(duration: 60, phase: .paused(remaining: 5)))
        #expect(!String(decoding: saved, as: UTF8.self).contains("session"))
        #expect(try JSONDecoder().decode(Countdown.self, from: saved).session == nil)
    }

    @MainActor @Test func focusCountsOnlyFinishedFocus() throws {
        func finish(_ session: FocusSession) throws -> TimerModel {
            let defaults = MemoryDefaults()
            let saved = Countdown(duration: 60, phase: .running(end: Date() - 1), session: session)
            defaults.set(try JSONEncoder().encode(saved), forKey: TimerModel.storageKey)
            let model = TimerModel(preferences: quiet(), defaults: defaults)
            model.start()
            model.setVisible(true)
            return model
        }
        let focus = try finish(.focus(minutes: 25))
        #expect(focus.focusLog.rounds == 1)
        #expect(try finish(.rest(minutes: 5)).focusLog.rounds == 0)
        focus.startBreak()
        #expect(focus.countdown.total == 300)
        focus.cancelTimer()
        #expect(focus.countdown == Countdown(duration: 60))
    }
    // MARK: Options

    @Test func savedOptionsFromBeforeStillLoad() throws {
        let values = Preferences.decode(Data(#"{"focusMinutes":40,"timerSound":false,"timerOptions":{"longBreakEvery":0}}"#.utf8))
        #expect(values.focusMinutes == 40 && !values.timerSound && values.timerOptions.longBreakEvery == 0)
        #expect(values.timerOptions.longBreakMinutes == 15 && values.timerOptions.presets.isEmpty)
        var changed = PreferenceValues()
        changed.timerOptions.addPreset()
        #expect(Preferences.decode(Preferences.encode(changed)) == changed)

        let old = try JSONDecoder().decode(FocusLog.self, from: Data(#"{"day":1000000,"rounds":3}"#.utf8))
        #expect(old.rounds(on: t0) == 3 && old.seconds(on: WallDay(t0, in: .current)) == 0)
    }

    // MARK: A week of focus

    private let berlin = TimeZone(identifier: "Europe/Berlin")!
    private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    @Test func focusPastMidnightCountsForBothDays() {
        var log = FocusLog()
        // 23:50 to 00:15 in Berlin.
        log.add(from: at("2026-03-10T22:50:00Z"), to: at("2026-03-10T23:15:00Z"), in: berlin)
        #expect(log.seconds(on: WallDay(2026, 3, 10)!) == 600 && log.seconds(on: WallDay(2026, 3, 11)!) == 900)
        #expect(TimerFormat.total(4500) == "1h 15m" && TimerFormat.total(7200) == "2h" && TimerFormat.total(600) == "10m")
        // The night the clocks change is an hour short, and no time is lost or made up.
        log.add(from: at("2026-03-28T22:30:00Z"), to: at("2026-03-29T01:30:00Z"), in: berlin)
        #expect(log.seconds(on: WallDay(2026, 3, 28)!) == 1800 && log.seconds(on: WallDay(2026, 3, 29)!) == 9000)
    }

    @Test func daysStayPutAfterAFlight() {
        var log = FocusLog()
        log.add(from: at("2026-03-10T08:00:00Z"), to: at("2026-03-10T09:00:00Z"), in: berlin)
        log.add(from: at("2026-03-11T01:00:00Z"), to: at("2026-03-11T01:30:00Z"), in: TimeZone(identifier: "America/Los_Angeles")!)
        #expect(log.seconds(on: WallDay(2026, 3, 10)!) == 5400 && log.seconds(on: WallDay(2026, 3, 11)!) == 0)
    }

    @Test func onlyNinetyDaysAreKept() throws {
        var log = FocusLog()
        let start = at("2026-03-10T08:00:00Z")
        for day in 0..<100 { log.add(from: start + Double(day) * 86_400, to: start + Double(day) * 86_400 + 60, in: .gmt) }
        let last = WallDay(2026, 3, 10)!.adding(99)
        #expect((0..<100).filter { log.seconds(on: last.adding(-$0)) == 60 } == Array(0..<90))
        #expect(try JSONDecoder().decode(FocusLog.self, from: JSONEncoder().encode(log)) == log)
    }

    @Test func aClockSetWrongForAMomentErasesNothing() {
        var log = FocusLog()
        log.add(from: at("2026-03-10T08:00:00Z"), to: at("2026-03-10T09:00:00Z"), in: .gmt)
        log.add(from: at("2031-01-01T08:00:00Z"), to: at("2031-01-01T08:01:00Z"), in: .gmt)
        #expect(log.seconds(on: WallDay(2026, 3, 10)!) == 3600)
    }

    @Test func aWeekStartsWhereTheCalendarSays() {
        var log = FocusLog()
        // Monday 9 March to Sunday 15 March. The Sunday before belongs to last week, or to this one.
        for (day, hours) in [(8, 1), (9, 2), (11, 4)] {
            let start = WallDay(2026, 3, day)!.start(in: .gmt)
            log.add(from: start, to: start + Double(hours) * 3600, in: .gmt)
        }
        let monday = FocusWeek(log, today: WallDay(2026, 3, 11)!, firstWeekday: 2)
        #expect(monday.total == 6 * 3600 && monday.lastTotal == 3600 && monday.days.map(\.day.day) == Array(9...15))
        #expect(monday.days.map(monday.level) == [0.5, 0, 1, 0, 0, 0, 0])
        let sunday = FocusWeek(log, today: WallDay(2026, 3, 11)!, firstWeekday: 1)
        #expect(sunday.total == 7 * 3600 && sunday.lastTotal == 0)
    }

    /// A focus round that began `ago` seconds ago and has not been counted.
    @MainActor private func focusing(for ago: TimeInterval, _ defaults: MemoryDefaults = MemoryDefaults()) throws -> TimerModel {
        let start = Date() - ago
        let saved = Countdown(phase: .running(end: start + 1500), session: .focus(minutes: 25), uncounted: start)
        defaults.set(try JSONEncoder().encode(saved), forKey: TimerModel.storageKey)
        let model = TimerModel(preferences: quiet(), defaults: defaults)
        model.start()
        return model
    }

    /// Both days, so the test also passes around midnight.
    @MainActor private func counted(_ model: TimerModel) -> Int {
        let today = WallDay(Date(), in: .current)
        return model.focusLog.seconds(on: today) + model.focusLog.seconds(on: today.adding(-1))
    }

    @MainActor @Test func aRoundCutShortCountsWhatWasSpent() throws {
        let model = try focusing(for: 600)
        model.pauseTimer()
        #expect((600...605).contains(counted(model)) && model.roundsToday == 0)
        model.pauseTimer()
        model.cancelTimer()
        #expect((600...605).contains(counted(model)), "A pause is not counted twice")
        let restarted = try focusing(for: 300)
        restarted.restartTimer()
        restarted.cancelTimer()
        #expect((300...305).contains(counted(restarted)))
        [model, restarted].forEach { $0.stop() }
    }

    @MainActor @Test func aFinishedRoundCountsItsLengthOnce() throws {
        let model = try focusing(for: 1600)
        #expect(counted(model) == 1500 && model.roundsToday == 1)
        model.cancelTimer()
        #expect(counted(model) == 1500)
        model.stop()
    }

    @MainActor @Test func timeAsleepIsNotFocus() throws {
        let defaults = MemoryDefaults(), model = try focusing(for: 600, defaults)
        model.macWillSleep()
        #expect((600...605).contains(counted(model)) && model.countdown.uncounted == nil)
        model.stop()
        // Woken after the end, with jpy started again: only the part before the sleep counts.
        var slept = model.countdown
        slept.phase = .running(end: Date() - 1)
        defaults.set(try JSONEncoder().encode(slept), forKey: TimerModel.storageKey)
        let later = TimerModel(preferences: quiet(), defaults: defaults)
        later.start()
        #expect((600...605).contains(counted(later)) && later.roundsToday == 1)
        later.stop()
    }

    /// Seconds into a round of 25 minutes. The rest of the row is what counts in the end.
    @MainActor @Test(arguments: [
        (sleep: 600, wake: 720, rounds: 1, focus: 1500), (sleep: 600, wake: 721, rounds: 0, focus: 1379),
        (sleep: 600, wake: 9000, rounds: 0, focus: 600), (sleep: 1400, wake: 30_000, rounds: 1, focus: 1500),
    ])
    func aRoundTheMacSleptThroughDoesNotCount(row: (sleep: Double, wake: Double, rounds: Int, focus: Int)) throws {
        let defaults = MemoryDefaults(), time = TestClock(), start = time.now, preferences = quiet()
        preferences.values.timerOptions.startsBreaks = false
        func model() -> TimerModel { TimerModel(preferences: preferences, defaults: defaults, clock: { time.now }) }
        let first = model()
        first.start()
        first.setFocusLength(1500)
        first.startFocus()
        time.now = start + row.sleep
        first.macWillSleep()
        first.stop()
        // Started again, so it also has to know this from what was saved.
        time.now = start + row.wake
        let second = model()
        second.start()
        time.now = max(time.now, start + 1500)
        second.clockChanged()
        let days = WallDay(start, in: .current), seconds = (0...1).reduce(0) { $0 + second.focusLog.seconds(on: days.adding($1)) }
        #expect(second.focusLog.rounds(on: start + 1500) == row.rounds && seconds == row.focus && !second.countdown.isRunning)
        // The next one is a new round.
        second.startFocus()
        #expect(second.countdown.wasSleptThrough == nil)
        second.stop()
    }

    @MainActor @Test func erasedFocusIsNotWrittenAgain() async throws {
        let defaults = MemoryDefaults(), model = try focusing(for: 600, defaults)
        model.pauseTimer()
        #expect(defaults.data(forKey: TimerModel.focusKey) != nil)
        model.resumeTimer()
        // What Erase everything does: stop every model, then clear all defaults.
        model.stop()
        defaults.stored = [:]
        try await Task.sleep(for: .milliseconds(50))
        #expect(defaults.stored.isEmpty)
    }

    @Test func longBreakComesAfterEveryNthRound() {
        var options = TimerOptions()
        #expect((0...8).filter(options.isLongBreak) == [4, 8])
        options.longBreakEvery = 0
        #expect(!(0...8).contains(where: options.isLongBreak))
    }

    @Test func fourPresetsAtMostWithDifferentNames() {
        var options = TimerOptions()
        (0..<6).forEach { _ in options.addPreset() }
        #expect(options.presets.count == 4 && Set(options.presets.map(\.name)).count == 4)
        #expect(FocusPreset(name: "  ", focus: 50, rest: 10).title == "50/10")
    }

    @MainActor @Test func presetSetsBothLengths() {
        let model = TimerModel(preferences: Preferences(defaults: nil), defaults: nil)
        model.preferences.values.timerOptions.presets = [FocusPreset(name: "Deep", focus: 50, rest: 10)]
        #expect(model.preset == nil)
        model.use(model.options.presets[0])
        #expect(model.focusMinutes == 50 && model.breakMinutes == 10 && model.preset?.name == "Deep")
    }

    /// A focus round that ends in a moment, with `rounds` already done today.
    /// A focus round that ends once jpy runs, however long the start takes.
    @MainActor private func focusEnding(after rounds: Int, _ preferences: Preferences) throws -> TimerModel {
        let defaults = MemoryDefaults(), time = TestClock()
        var log = FocusLog()
        (0..<rounds).forEach { _ in log.addRound(at: time.now) }
        defaults.set(try JSONEncoder().encode(log), forKey: TimerModel.focusKey)
        let saved = Countdown(duration: 60, phase: .running(end: time.now + 0.2), session: .focus(minutes: 25))
        defaults.set(try JSONEncoder().encode(saved), forKey: TimerModel.storageKey)
        let model = TimerModel(preferences: preferences, defaults: defaults, clock: { time.now })
        model.start()
        #expect(model.countdown.isRunning)
        time.now += 1
        return model
    }

    @MainActor @Test func breaksStartByThemselvesUnlessTurnedOff() async throws {
        let preferences = quiet()
        #expect(preferences.values.timerOptions.startsBreaks)
        let short = try focusEnding(after: 0, preferences)
        try await eventually("starts a break") { short.countdown.session == .rest(minutes: 5) }
        #expect(short.countdown.isRunning && short.roundsToday == 1 && short.compact?.text != "Done")
        let long = try focusEnding(after: 3, preferences)
        try await eventually("starts a long break") { long.countdown.session == .rest(minutes: 15) }
        short.stop()
        long.stop()

        preferences.values.timerOptions.startsBreaks = false
        let waits = try focusEnding(after: 3, preferences)
        try await eventually("ends") { waits.announcesEnd }
        #expect(!waits.countdown.isRunning && waits.isLongBreakNext && waits.nextRound == .rest(minutes: 15))
        waits.setVisible(true)
        #expect(waits.nextRound == nil, "The tile has its own button")
        waits.stop()
    }

    @MainActor @Test func closedTextFollowsTheOption() {
        let model = TimerModel(preferences: Preferences(defaults: nil), defaults: nil)
        model.setDuration(600)
        model.startTimer()
        #expect(model.compact?.text == "10:00")
        model.preferences.values.timerOptions.closedText = .endTime
        guard case .running(let end) = model.countdown.phase else { return }
        #expect(model.compact?.text == end.formatted(date: .omitted, time: .shortened))
        model.pauseTimer()
        #expect(model.compact?.text == "10:00")
        model.cancelTimer()
    }

    @MainActor @Test func secondsTickOnlyWhileSomethingShowsThem() async throws {
        let preferences = quiet()
        preferences.values.compactOrder = []
        let model = TimerModel(preferences: preferences, defaults: MemoryDefaults())
        model.start()
        #expect(!model.isTicking)
        model.setDuration(600)
        model.startTimer()
        #expect(!model.isTicking)
        preferences.values.compactOrder = [.timer]
        try await eventually("ticks once shown") { model.isTicking }
        preferences.values.compactOrder = []
        try await eventually("rests") { !model.isTicking }
        model.setVisible(true)
        #expect(model.isTicking)
        model.setVisible(false)
        #expect(!model.isTicking && model.countdown.isRunning)
        model.stop()
    }
}
