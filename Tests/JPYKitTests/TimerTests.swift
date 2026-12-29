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
        try await Task.sleep(for: .seconds(1.3))
        #expect(model.compact?.text == "Done")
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
}
