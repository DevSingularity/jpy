import Foundation
import Testing
@testable import JPYKit

/// Never touches disk.
private final class MemoryDefaults: UserDefaults {
    var stored: [String: Data] = [:]
    override func data(forKey key: String) -> Data? { stored[key] }
    override func set(_ value: Any?, forKey key: String) { stored[key] = value as? Data }
}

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
        #expect(TapeScale(unit: .hour).stepped(Countdown.longest, by: 1) == Countdown.longest)
        #expect(TapeScale(unit: .minute).stepped(30, by: -1) == 30)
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
            let model = TimerModel(preferences: Preferences(defaults: nil), defaults: defaults)
            model.start()
            return model
        }
        let recent = try relaunch(endedAgo: 5)
        #expect(recent.compact?.text == "Done")
        recent.setVisible(true)
        #expect(recent.compact == nil)
        #expect(try relaunch(endedAgo: 600).compact == nil)
    }

    @MainActor @Test func timerFinishesOnTime() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.timerSound = false
        let model = TimerModel(preferences: preferences, defaults: nil)
        model.setDuration(1)
        model.startTimer()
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
        let defaults = MemoryDefaults()
        let model = TimerModel(preferences: quiet(), defaults: defaults)
        defaults.set(try JSONEncoder().encode(Countdown(duration: 60, phase: .running(end: Date() + 0.05))), forKey: TimerModel.storageKey)
        model.start()
        Thread.sleep(forTimeInterval: 0.1)
        model.clockChanged()
        #expect(model.compact?.text == "Done")
        model.stop()
        #expect(model.compact == nil)
    }

    @MainActor @Test func finishedStateClearsAfterAMinute() async throws {
        let defaults = MemoryDefaults()
        let ended = Date() - (TimerModel.announcement - 0.3)
        defaults.set(try JSONEncoder().encode(Countdown(duration: 60, phase: .running(end: ended))), forKey: TimerModel.storageKey)
        let model = TimerModel(preferences: quiet(), defaults: defaults)
        model.start()
        #expect(model.compact?.text == "Done")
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
        log.add(1500, at: t0)
        log.add(1500, at: t0)
        #expect(log.rounds(on: t0) == 2)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: t0)!
        #expect(log.rounds(on: tomorrow) == 0)
        log.add(1500, at: tomorrow)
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
        #expect(old.rounds(on: t0) == 3 && old.seconds(on: t0) == 0)
    }

    @Test func focusTimeAddsUpWithinADay() {
        var log = FocusLog()
        log.add(1500, at: t0)
        log.add(3000, at: t0)
        #expect(log.seconds(on: t0) == 4500 && TimerFormat.total(4500) == "1h 15m")
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: t0)!
        #expect(log.seconds(on: tomorrow) == 0)
        log.add(600, at: tomorrow)
        #expect(log.seconds(on: tomorrow) == 600)
        #expect(TimerFormat.total(7200) == "2h" && TimerFormat.total(600) == "10m")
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
    @MainActor private func focusEnding(after rounds: Int, _ preferences: Preferences) throws -> TimerModel {
        let defaults = MemoryDefaults()
        var log = FocusLog()
        (0..<rounds).forEach { _ in log.add(1500, at: Date()) }
        defaults.set(try JSONEncoder().encode(log), forKey: TimerModel.focusKey)
        let saved = Countdown(duration: 60, phase: .running(end: Date() + 0.2), session: .focus(minutes: 25))
        defaults.set(try JSONEncoder().encode(saved), forKey: TimerModel.storageKey)
        let model = TimerModel(preferences: preferences, defaults: defaults)
        model.start()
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
