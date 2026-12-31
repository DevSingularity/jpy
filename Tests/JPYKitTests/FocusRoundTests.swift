import EventKit
import Foundation
import SwiftUI
import Testing
@testable import JPYKit

/// The name of a focus round, and the event it leaves in a calendar. No test touches a real calendar.
@MainActor @Suite struct FocusRoundTests {
    let time = TestClock(Date(timeIntervalSinceReferenceDate: 800_000_000)), defaults = MemoryDefaults(), calendar = PretendCalendar()

    private func choices(keeps: Bool = true, in id: String? = nil, breaks: Bool = false) -> Preferences {
        let preferences = Preferences(defaults: nil)
        preferences.values.timerSound = false
        preferences.values.timerOptions.startsBreaks = breaks
        (preferences.values.timerOptions.keepsRounds, preferences.values.timerOptions.roundCalendar) = (keeps, id)
        return preferences
    }

    private func timer(_ preferences: Preferences? = nil) -> TimerModel {
        let model = TimerModel(preferences: preferences ?? choices(), defaults: defaults, clock: { [time] in time.now }, calendar: calendar)
        model.start()
        return model
    }

    private func end(_ model: TimerModel, after seconds: TimeInterval = 1500) {
        time.now += seconds
        model.clockChanged()
    }

    private var saved: String { defaults.data(forKey: TimerModel.storageKey).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    // MARK: The name

    @Test func aNameStaysWithItsRoundAndIsSavedOnlyWhileItRuns() async throws {
        let first = timer()
        first.startFocus(minutes: nil, on: "Quarterly report")
        #expect(first.countdown.name == "Quarterly report" && saved.contains("Quarterly report"))
        #expect(first.compact?.spokenText.hasPrefix("Quarterly report") == true && first.compact?.leading == nil)
        first.stop()
        let second = timer()
        #expect(second.countdown.name == "Quarterly report" && second.name == "Quarterly report")
        end(second)
        try await eventually("the calendar has it") { !second.isWriting }
        #expect(!saved.contains("Quarterly") && calendar.added.map(\.name) == ["Quarterly report"])
        #expect(second.compact?.text == "Done" && second.compact?.leading == "Quarterly…")
        second.stop()
    }

    @Test func theRoundAfterABreakGoesOnWithTheNameUntilItIsDismissed() {
        let model = timer(choices(keeps: false))
        model.name = "  Report\n"
        model.startFocus()
        #expect(model.countdown.name == "Report")
        end(model)
        model.startBreak()
        #expect(model.countdown.name == nil && !saved.contains("Report"))
        model.startFocus()
        #expect(model.countdown.name == "Report")
        model.cancelTimer()
        model.startFocus()
        #expect(model.countdown.name == nil && model.name.isEmpty)
        model.name = "Report"
        model.startTimer(minutes: 5)
        #expect(model.countdown.name == nil && model.name.isEmpty, "A plain timer has no name")
        model.stop()
    }

    @Test func withoutANameNothingChanges() {
        let model = timer(choices(keeps: false))
        model.startFocus()
        #expect(model.compact?.text == "25:00" && model.compact?.leading == nil && model.compact?.spokenText == "25 minutes left")
        #expect(!saved.contains("name") && !saved.contains("unwritten"))
        end(model)
        #expect(model.compact?.leading == nil && model.countdown.unwritten == nil && calendar.questions == 0)
        model.stop()
    }

    @Test func theNameShowsWhileClosedOnlyWhenChosen() {
        let preferences = choices(keeps: false), model = timer(preferences)
        preferences.values.timerOptions.closedText = .nameAndTime
        model.startFocus()
        #expect(model.compact?.leading == nil)
        model.startFocus(minutes: 50, on: "Report")
        #expect(model.compact?.leading == "Report" && model.compact?.text == "50:00" && model.focusMinutes == 25)
        model.stop()
    }

    @Test func aBreakThatStartsByItselfStillSaysWhatEnded() {
        let model = timer(choices(keeps: false, breaks: true))
        var said: [HUDEvent] = []
        model.warn = { said.append($0) }
        model.startFocus()
        end(model)
        #expect(said.isEmpty && model.countdown.session?.isFocus == false)
        model.startFocus(minutes: 25, on: "Report")
        end(model)
        #expect(said.map(\.leading) == ["Report"] && said.map(\.text) == ["Ended \(model.label(time.now))"])
        model.stop()
    }

    @Test func aNameFromElsewhereIsOneShortLine() {
        #expect(RoundName.clean(" \n\u{202E} ") == nil && RoundName.clean("a\u{7}b\nc") == "a b c")
        #expect(RoundName.clean(String(repeating: "word ", count: 400))!.count <= RoundName.limit)
    }

    @Test func escapeLeavesTheFieldAndKeepsWhatWasTyped() {
        let model = timer()
        #expect(!model.escape())
        (model.isFocusing, model.isNaming, model.name) = (true, true, "Report")
        #expect(model.escape() && !model.isNaming && model.name == "Report" && !model.escape())
        model.stop()
    }

    // MARK: The calendar

    @Test func aFinishedRoundBecomesOneEvent() async throws {
        let model = timer(choices(in: "work")), start = time.now
        model.startFocus(minutes: 25, on: "Report")
        end(model)
        try await eventually("written") { !model.isWriting }
        #expect(calendar.added == [FinishedRound(name: "Report", start: start, end: start + 1500)] && calendar.places == ["work"])
        #expect(model.roundsToday == 1 && model.keeper.failure == nil)
        // Neither a clock change, a break nor another start writes it again.
        model.clockChanged()
        model.startBreak()
        end(model, after: 300)
        model.stop()
        let again = timer()
        try await Task.sleep(for: .milliseconds(30))
        #expect(calendar.added.count == 1 && !again.isWriting)
        again.stop()
    }

    @Test func anEventIsAsLongAsTheFocusWasAndEndsWithIt() async throws {
        let model = timer()
        model.startFocus()
        time.now += 600
        model.pauseTimer()
        time.now += 7200
        model.resumeTimer()
        model.extendTimer()
        end(model, after: 1200)
        try await eventually("written") { !model.isWriting }
        #expect(calendar.added == [FinishedRound(name: nil, start: time.now - 1800, end: time.now)], "Without the two hours of the pause")
        #expect(calendar.added.first?.title == "Focus")
        model.stop()
    }

    @Test func onlyWhatCountsAsARoundIsWritten() async throws {
        let model = timer()
        model.startFocus(minutes: 25, on: "Asleep")
        time.now += 600
        model.macWillSleep()
        time.now += 600
        model.macDidWake()
        end(model, after: 300)
        #expect(model.countdown.phase == .finished(at: time.now) && !model.isWriting && model.roundsToday == 0)
        model.startFocus(minutes: 25, on: "Cut short")
        time.now += 600
        model.cancelTimer()
        model.startTimer(minutes: 1)
        end(model, after: 60)
        model.startBreak()
        end(model, after: 300)
        try await Task.sleep(for: .milliseconds(30))
        #expect(calendar.added.isEmpty && calendar.questions == 0)
        model.stop()
    }

    @Test func aRoundThatEndedWhileJpyWasClosedIsWrittenOnce() async throws {
        let first = timer()
        first.startFocus(minutes: 25, on: "Report")
        first.stop()
        let end = time.now + 1500
        time.now += 9000
        let second = timer()
        try await eventually("written") { !second.isWriting }
        #expect(calendar.added.map(\.end) == [end] && second.missedEnd == end)
        second.stop()
    }

    /// What is left when jpy ends between the end of a round and the answer of the calendar.
    private func crashed(isSent: Bool) throws {
        let round = FinishedRound(name: "Report", start: time.now - 1500, end: time.now, isSent: isSent)
        defaults.set(try JSONEncoder().encode(Countdown(phase: .finished(at: time.now), session: .focus(minutes: 25), unwritten: [round])), forKey: TimerModel.storageKey)
    }

    @Test(arguments: [(false, false, 1), (true, false, 1), (true, true, 0)])
    func aCrashNeitherLosesARoundNorWritesItTwice(isSent: Bool, isThere: Bool, writes: Int) async throws {
        try crashed(isSent: isSent)
        calendar.isThere = isThere
        let model = timer()
        #expect(model.wasRunning, "So it starts also without a place in the notch")
        try await eventually("settled") { !model.isWriting }
        #expect(calendar.added.count == writes && model.keeper.failure == nil && !saved.contains("Report"))
        model.stop()
    }

    /// Reading would make macOS ask for full access, and writing could make a second event.
    @Test func withoutTheRightToReadAnUnansweredRoundIsNotWrittenAgain() async throws {
        try crashed(isSent: true)
        calendar.answer = .writeOnly
        let model = timer()
        try await eventually("settled") { !model.isWriting }
        #expect(calendar.added.isEmpty && calendar.reads == 0 && model.keeper.failure == .unsure)
        model.stop()
    }

    @Test func aCalendarThatRefusesCostsNothingButTheEvent() async throws {
        calendar.error = CocoaError(.fileWriteOutOfSpace)
        let model = timer()
        model.startFocus(minutes: 25, on: "Report")
        end(model)
        try await eventually("settled") { !model.isWriting }
        #expect(model.keeper.failure == .refused && model.roundsToday == 1 && calendar.tries == 1 && !saved.contains("Report"))
        // It is over with that round, also after the calendar works again.
        calendar.error = nil
        model.startFocus(minutes: 25, on: "Next")
        #expect(model.keeper.failure == nil)
        end(model)
        try await eventually("written") { !model.isWriting }
        #expect(calendar.added.map(\.name) == ["Next"])
        model.stop()
    }

    @Test(arguments: [CalendarAccess.notAsked, .denied, .restricted])
    func withoutPermissionARoundCountsAndNobodyIsAsked(_ access: CalendarAccess) async throws {
        calendar.answer = access
        let model = timer()
        model.startFocus()
        end(model)
        try await eventually("settled") { !model.isWriting }
        #expect(model.keeper.failure == .noAccess && model.roundsToday == 1 && calendar.asked.isEmpty && calendar.tries == 0)
        model.stop()
    }

    @Test func twoRoundsWaitForASlowCalendarInOrder() async throws {
        calendar.isSlow = true
        let model = timer()
        for name in ["One", "Two"] {
            model.startFocus(minutes: 1, on: name)
            end(model, after: 60)
        }
        #expect(model.countdown.unwritten?.map(\.name) == ["One", "Two"])
        calendar.isSlow = false
        try await eventually("both") { !model.isWriting }
        #expect(calendar.added.map(\.name) == ["One", "Two"])
        model.stop()
    }

    @Test func switchedOffNothingIsWrittenAfterAll() async throws {
        try crashed(isSent: false)
        let model = timer(choices(keeps: false))
        #expect(!model.isWriting && !saved.contains("Report"))
        model.stop()
        #expect(calendar.questions == 0)
    }

    @Test func erasedRoundsStayErased() async throws {
        calendar.isSlow = true
        let model = timer()
        model.startFocus(minutes: 1, on: "Report")
        end(model, after: 60)
        model.stop()
        defaults.stored = [:]
        calendar.isSlow = false
        try await eventually("the calendar answers") { calendar.added.count == 1 }
        try await Task.sleep(for: .milliseconds(30))
        #expect(defaults.stored.isEmpty)
    }

    /// An event that is only made, never saved, asks nobody for anything.
    @Test func theEventIsMarkedAsFree() {
        let round = FinishedRound(name: "Report", start: time.now - 1500, end: time.now), event = EventReader.event(for: round, in: nil, of: EKEventStore())
        #expect(event.title == "Report" && event.startDate == round.start && event.endDate == round.end && !event.isAllDay)
        #expect(event.availability == .free || event.availability == .notSupported, "Without a calendar macOS may not say")
    }

    // MARK: Permission and settings

    @Test func switchingItOnAsksOnlyToAddEvents() async {
        let keeper = RoundKeeper(calendar)
        calendar.answer = .notAsked
        await keeper.refresh()
        #expect(calendar.asked.isEmpty && keeper.access == .notAsked)
        calendar.grants = .writeOnly
        await keeper.allowAdding()
        #expect(calendar.asked == ["add"] && keeper.access == .writeOnly && keeper.list == nil && calendar.reads == 0)
        await keeper.allowAdding()
        #expect(calendar.asked == ["add"], "Once is enough")
        calendar.grants = .granted
        await keeper.allowChoosing()
        #expect(calendar.asked == ["add", "read"] && keeper.list?.sources.map(\.id) == ["work", "home"] && !keeper.requestFailed)
    }

    @Test func aQuestionMacOSDoesNotShowLeadsToSystemSettings() async {
        let keeper = RoundKeeper(calendar)
        calendar.answer = .writeOnly
        await keeper.allowChoosing()
        #expect(keeper.requestFailed && keeper.access == .writeOnly)
    }

    @Test func noSetupAndNoFileTurnsItOn() throws {
        let values = PreferenceValues()
        #expect(!values.timerOptions.keepsRounds && values.timerOptions.roundCalendar == nil)
        for path in ["timerOptions.keepsRounds", "timerOptions.roundCalendar"] {
            #expect(PreferenceValues.personal.contains(path) && SetupFile.rules[path] == nil)
        }
        #expect(Preferences.decode(Data(#"{"timerOptions":{"closedText":"endTime"}}"#.utf8)).timerOptions.closedText == .endTime)
    }

    // MARK: Search and Tasks

    @Test(arguments: [
        ("focus 25 on the report", 25, "the report"), ("Focus on Q3 on Friday", nil, "Q3 on Friday"), ("focus for 50 min on taxes", 50, "taxes"), ("focus 1h", 60, nil), ("focus 25 on", 25, nil),
    ] as [(String, Int?, String?)])
    func searchUnderstandsARound(_ text: String, _ minutes: Int?, _ name: String?) { #expect(QuickAction.parse(text) == .focus(minutes: minutes, on: name)) }

    @Test(arguments: ["focus", "focus on", "focus report.pdf", "focus 2024 notes", "focus 500 on taxes", "focus 10s on taxes", "focused on it"])
    func searchLeavesTheRestAlone(_ text: String) { #expect(QuickAction.parse(text) == nil) }

    @Test func searchAndTasksStartARoundWithAName() {
        let model = TimerModel(preferences: choices(), defaults: defaults, clock: { [time] in time.now }, calendar: calendar)
        let services = Services(preferences: model.preferences, isDemo: true, timer: model)
        #expect(services.perform(.focus(minutes: 40, on: "Report")))
        #expect(model.countdown.name == "Report" && model.countdown.session == .focus(minutes: 40))
        services.focus(on: "Call\nSam")
        #expect(model.countdown.name == "Call Sam" && model.countdown.session == .focus(minutes: 25))
        model.cancelTimer()
    }

    @Test func aTaskOffersFocusOnlyWhereATimerCanStart() {
        let tasks = TasksModel(connections: Connections(store: MemorySecretStore(), defaults: nil))
        tasks.loadDemo()
        #expect(!tasks.canFocus)
        var names: [String] = []
        tasks.startFocus = { names.append($0) }
        tasks.focus(on: tasks.openItems[0])
        #expect(tasks.canFocus && names == [tasks.openItems[0].title] && tasks.note?.isFailure == false)
    }
}

/// Stands in for macOS, so no test writes to a real calendar or causes a question.
final class PretendCalendar: RoundCalendar, @unchecked Sendable {
    var answer = CalendarAccess.granted
    /// What the next question leads to. nil when macOS shows none.
    var grants: CalendarAccess?
    var error: (any Error)?
    var isThere = false
    var isSlow = false
    private(set) var asked: [String] = []
    private(set) var questions = 0
    private(set) var reads = 0
    private(set) var tries = 0
    private(set) var added: [FinishedRound] = []
    private(set) var places: [String?] = []

    @MainActor func access() async -> CalendarAccess { questions += 1; return answer }
    @MainActor func requestAdding() async { asked.append("add"); answer = grants ?? answer }
    @MainActor func requestAccess() async { asked.append("read"); answer = grants ?? answer }
    @MainActor func calendars() async -> CalendarList {
        reads += 1
        let account = CalendarAccount(id: "", kind: .mac, title: "On this Mac")
        return CalendarList(sources: ["work", "home"].map { CalendarSource(id: $0, title: $0, account: account, color: .red) }, defaultID: "home")
    }
    @MainActor func has(_ round: FinishedRound) async -> Bool { reads += 1; return isThere }
    @MainActor func add(_ round: FinishedRound, to calendarID: String?) async throws {
        while isSlow { try? await Task.sleep(for: .milliseconds(5)) }
        tries += 1
        if let error { throw error }
        added.append(round)
        places.append(calendarID)
    }
}
