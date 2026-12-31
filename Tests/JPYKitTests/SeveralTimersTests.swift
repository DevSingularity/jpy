import Foundation
import Testing
@testable import JPYKit

@MainActor @Suite struct SeveralTimersTests {
    private let time = TestClock(Date(timeIntervalSinceReferenceDate: 800_000_000)), defaults = MemoryDefaults(), calendar = PretendCalendar()
    private let preferences = Preferences(defaults: nil), heard = Heard()

    private final class Heard {
        var rings = 0
        var said: [HUDEvent] = []
    }

    private func timer() -> TimerModel {
        let model = TimerModel(preferences: preferences, defaults: defaults, clock: { [time] in time.now }, ring: { [heard] _ in heard.rings += 1 }, calendar: calendar)
        model.warn = { [heard] in heard.said.append($0) }
        model.start()
        return model
    }

    private func pass(_ seconds: TimeInterval, _ model: TimerModel) {
        time.now += seconds
        model.clockChanged()
    }

    private func titles(_ model: TimerModel) -> [String] { model.listed.map { $0.name ?? $0.kind } }

    @Test func theClosedNotchShowsTheOneThatEndsNext() {
        let model = timer()
        model.addTimer(600, name: " Pasta\n")
        #expect(model.compact?.text == "10:00" && model.compact?.leading == nil && model.beside.isEmpty, "One timer looks as it always did")
        model.addTimer(300)
        #expect(model.compact?.text == "5:00" && model.compact?.leading == nil && model.compact?.spokenText == "5 minutes left, 1 more running")
        #expect(titles(model) == ["5 min timer", "Pasta"] && model.beside == [.main])
        pass(300, model)
        #expect(model.compact?.text == "Done" && heard.rings == 1 && model.isRunning)
        pass(60, model)
        model.dismissEnd()
        #expect(model.compact?.text == "4:00" && model.compact?.spokenText == "Pasta, 4 minutes left")
        #expect(model.others.isEmpty && model.place == .main)
        model.stop()
    }

    @Test func eachEndIsHeardAndSaysItsName() {
        let model = timer()
        model.addTimer(60, name: "Tea")
        model.addTimer(120, name: "Eggs")
        pass(60, model)
        #expect(model.compact?.leading == "Tea" && model.ended == .main && heard.rings == 1)
        pass(60, model)
        #expect(model.compact?.leading == "Eggs" && heard.rings == 2 && !model.isRunning)
        model.setVisible(true)
        #expect(model.shown.name == "Eggs" && model.ended == nil && model.beside == [.main], "It opens on what the closed notch said")
        model.cancelTimer()
        #expect(model.shown.name == "Tea" && model.shown.phase != .idle)
        model.cancelTimer()
        #expect(model.shown.phase == .idle && !model.isAdding)
        model.stop()
    }

    @Test func aRestartBringsAllOfThemBack() {
        let first = timer()
        first.addTimer(600, name: "Pasta")
        first.addTimer(1200)
        first.addTimer(60, name: "Tea")
        first.pauseTimer()
        first.stop()
        #expect(first.wasRunning)
        time.now += 300
        let second = timer()
        #expect(titles(second) == ["Pasta", "20 min timer", "Tea"] && second.listed.map(\.left) == ["5:00 left", "15:00 left", "Paused, 1:00 left"])
        second.stop()
        // Over long before jpy came back: said, without a sound.
        time.now += 600
        let third = timer()
        #expect(heard.rings == 0 && heard.said.map(\.leading) == ["Pasta"] && titles(third) == ["20 min timer", "Tea"])
        third.stopAll()
        #expect(defaults.data(forKey: TimerModel.othersKey) == nil && !third.wasRunning && third.compact == nil)
        third.stop()
    }

    @Test func onlyASideTimerIsReasonEnoughToGoOnAfterARestart() {
        let model = timer()
        model.addTimer(60)
        model.addTimer(600)
        model.stop(.main)
        model.stop()
        #expect(!model.countdown.isRunning && model.wasRunning)
    }

    @Test func sleepEndsEachOnItsOwnTime() {
        let model = timer()
        model.addTimer(60, name: "Tea")
        model.addTimer(3600, name: "Bread")
        model.addTimer(7200)
        model.macWillSleep()
        time.now += 3630
        model.macDidWake()
        model.clockChanged()
        #expect(heard.said.map(\.leading) == ["Tea"] && model.compact?.leading == "Bread" && heard.rings == 1, "One is old news, one has just ended")
        #expect(titles(model) == ["2h timer"])
        model.stop()
    }

    @Test func aRoundRunsBesideThemAndThereIsOneAtATime() async throws {
        preferences.values.timerOptions.keepsRounds = true
        preferences.values.timerOptions.startsBreaks = false
        let model = timer()
        model.addTimer(3000, name: "Bread")
        model.startFocus(minutes: 25, on: "Report")
        #expect(model.countdown.session == .focus(minutes: 25) && model.others.map(\.run.name) == ["Bread"] && titles(model) == ["Report", "Bread"])
        model.addTimer(60, name: "Tea")
        #expect(model.place != .main && model.countdown.session != nil)
        pass(60, model)
        #expect(model.nextRound == nil && model.compact?.leading == "Tea", "The end of a timer offers no break")
        model.startFocus(minutes: 30, on: nil)
        #expect(model.countdown.session == .focus(minutes: 30) && titles(model) == ["focus round", "Bread"])
        #expect(model.focusLog.seconds(on: WallDay(time.now, in: .current)) == 60, "What was cut short still counts")
        pass(1800, model)
        #expect(model.nextRound != nil && model.roundsToday == 1 && model.isRunning)
        try await eventually("the calendar has it") { !model.isWriting }
        #expect(calendar.added.count == 1)
        model.startBreak()
        #expect(titles(model) == ["break", "Bread"])
        model.stop()
    }

    @Test func aTimerThatEndsDuringARoundLeavesTheRoundAlone() {
        let services = Services(preferences: preferences, timer: timer())
        services.timer.startFocus(minutes: 25, on: "Report")
        services.timer.addTimer(60)
        pass(60, services.timer)
        #expect(services.holdsAlerts && services.timer.countdown.isRunning)
        services.timer.stop(.main)
        #expect(!services.holdsAlerts)
        services.timer.stop()
    }

    @Test func fourAtMostAndNoneIsLostSilently() {
        let model = timer()
        #expect((1...TimerModel.limit).allSatisfy { model.addTimer($0 * 600) } && !model.hasRoom)
        #expect(!model.addTimer(60) && model.listed.count == TimerModel.limit)
        model.startFocus()
        #expect(model.listed.count == TimerModel.limit + 1, "A round finds a place all the same")
        pass(600, model)
        #expect(model.hasRoom && model.addTimer(60) && model.others.count == TimerModel.limit, "What is over makes room")
        model.stop()
    }

    @Test func settingOneMoreLeavesTheOthersAlone() {
        let model = timer()
        model.setDuration(1500)
        model.startTimer()
        model.add()
        #expect(model.isAdding && model.shown.phase == .idle && model.shown.duration == 1500)
        model.setDuration(60)
        #expect(model.countdown.duration == 1500)
        #expect(model.escape() && !model.isAdding && model.place == .main && !model.escape())
        model.add()
        model.startTimer(minutes: 5)
        #expect(model.shown.duration == 300 && model.shown.isRunning && model.countdown.duration == 1500)
        model.pauseTimer()
        #expect(model.countdown.isRunning && !model.shown.isRunning)
        model.extendTimer()
        #expect(model.shown.secondsLeft(at: time.now) == 600 && model.countdown.secondsLeft(at: time.now) == 1500)
        model.stop()
    }

    @Test func whileARoundRunsTheTapeOnlySetsATimer() {
        let model = timer()
        model.startFocus()
        model.isFocusing = true
        model.add()
        #expect(!model.offersRound && !model.setsRound)
        model.startTimer(minutes: 1)
        #expect(model.countdown.session?.isFocus == true && model.shown.session == nil && model.shown.duration == 60)
        model.stop()
    }

    @Test func aNameCanComeLater() {
        let model = timer()
        model.addTimer(600)
        model.startNaming()
        model.label = "  Pasta\u{202E}\n" + String(repeating: "x", count: 500)
        model.saveName()
        #expect(model.countdown.name?.hasPrefix("Pasta") == true && model.countdown.name!.count <= RoundName.limit && !model.isNaming)
        model.startNaming()
        #expect(model.label == model.countdown.name)
        model.restartTimer()
        #expect(model.countdown.name?.hasPrefix("Pasta") == true && model.name.isEmpty, "And never becomes the name of a round")
        model.stop()
    }

    @Test func savedOnesAreCheckedBeforeTheyRun() throws {
        let sane = SideTimer(run: Countdown(duration: 60, phase: .running(end: time.now + 60)))
        defaults.set(try JSONEncoder().encode(Array(repeating: sane, count: 50)), forKey: TimerModel.othersKey)
        let model = timer()
        #expect(model.others.count == TimerModel.limit)
        model.stop()
        for text in ["[]", "7", #"[{"id":"x"}]"#, #"[{"id":"\#(UUID().uuidString)","run":{"duration":60,"phase":{"running":{"end":1e300}}}}]"#] {
            defaults.set(Data(text.utf8), forKey: TimerModel.othersKey)
            let model = timer()
            #expect(model.others.isEmpty && model.shown.phase == .idle)
            model.stop()
        }
    }

    // MARK: Search

    @Test(arguments: [("timer 10 pasta", 600, "pasta"), ("timer for 1h 30m for the roast", 5400, "the roast"), ("timer 90s Tea", 90, "Tea")])
    func aTimerCanHaveAName(text: String, seconds: Int, name: String) { #expect(QuickAction.parse(text) == .timer(seconds, name: name)) }

    @Test(arguments: ["timer 5 min", "timer 1h 30m", "10 minute timer", "countdown 10"]) func aLengthIsNoName(text: String) {
        guard case .timer(_, nil, 0)? = QuickAction.parse(text) else { Issue.record("\(text) got a name"); return }
    }

    @Test(arguments: ["timer pasta", "timer 10 for", "countdown 14 march", "timers 3 b"]) func otherWordsStartNoTimer(text: String) { #expect(QuickAction.parse(text) == nil) }

    @Test func searchSaysWhatHappensToTheOthers() {
        let model = timer()
        func rows(_ action: QuickAction) -> [QuickAction] { QuickTimers(listed: model.listed, hasRoom: model.hasRoom).meant(action) }
        #expect(rows(.timer(600)) == [.timer(600)] && rows(.stopTimer) == [.stopTimer])
        model.addTimer(600, name: "Pasta")
        #expect(rows(.timer(60)).map(\.title) == ["Start another timer for 1 minute"] && rows(.timer(60))[0].summary.hasPrefix("Runs beside the timer you have."))
        #expect(rows(.stopTimer) == [.stopTimer], "With one there is nothing to choose")
        model.addTimer(300)
        #expect(rows(.stopTimer).map(\.title) == ["Stop the 5 min timer", "Stop “Pasta”", "Stop all 2 timers"] && rows(.stopTimer)[1].summary == "10:00 left. The others go on.")
        #expect(Set(rows(.stopTimer).map { QuickItem(content: .action($0)).id }).count == 3)
        model.addTimer(60)
        model.addTimer(60)
        #expect(rows(.timer(60)) == [.timersFull])
        model.stop()
    }

    @Test func stoppingFromSearchStopsTheRightOne() throws {
        let services = Services(preferences: preferences, timer: timer())
        let model = services.timer
        #expect(services.perform(.timer(600, name: "Pasta")) && services.perform(.timer(300)))
        let pasta = try #require(model.listed.first { $0.name == "Pasta" })
        #expect(services.perform(.stopOne(pasta)) && titles(model) == ["5 min timer"])
        #expect(services.perform(.stopOne(pasta)) && titles(model) == ["5 min timer"], "One that is gone stops no other")
        while model.hasRoom { model.addTimer(60) }
        #expect(!services.perform(.timer(60)) && !services.perform(.timersFull), "The tile shows, to stop one")
        #expect(services.perform(.stopAll(4)) && !model.isRunning)
        model.stop()
    }

    @Test func aSecondEndIsAlsoSaidWithoutAPlaceInTheNotch() async throws {
        preferences.values.pages = [Page(left: .weather, right: nil)]
        (preferences.values.pinned, preferences.values.compactOrder) = ([], [])
        let services = Services(preferences: preferences, timer: timer())
        services.visit(.timer)
        services.timer.addTimer(60, name: "Tea")
        services.timer.addTimer(90, name: "Eggs")
        pass(60, services.timer)
        try await eventually("tea is said") { services.hud.current?.leading == "Tea" }
        pass(30, services.timer)
        try await eventually("eggs are said") { services.hud.current?.leading == "Eggs" }
        services.timer.stopAll()
        try await eventually("it is released") { !services.isVisiting(.timer) }
    }
}
