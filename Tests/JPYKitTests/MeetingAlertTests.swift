import AppKit
import Testing
@testable import JPYKit

@MainActor @Suite struct MeetingAlertTests {
    /// Tuesday 10 March 2026, 10:00, on this Mac's own clock.
    private let ten = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 10))!
    private let preferences = Preferences(defaults: nil)

    private func event(_ title: String, _ start: Date, minutes: Double = 60, call: Bool = false, guests: [String] = []) -> CalendarEvent {
        CalendarEvent(item: title, title: title, start: start, end: start + minutes * 60, calendarID: "work", color: .red,
                      meeting: call ? MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"]) : nil, guests: guests.map { EventGuest(name: $0, answer: .yes) })
    }

    /// Running with the alert on, once the events are read. Nothing here waits for a time.
    private func model(_ events: [CalendarEvent], _ clock: TestClock, alert: CalendarOptions.Alert = .one) async throws -> (CalendarModel, Events) {
        preferences.values.calendarOptions.alert = alert
        let reader = Events(events), model = CalendarModel(preferences: preferences, reader: reader, clock: { clock.now }, openCall: { _, _ in })
        model.start()
        try await eventually("reads") { model.list != nil }
        return (model, reader)
    }

    private func titles(_ model: CalendarModel) -> [String] { model.alert.events.map(\.title) }

    // MARK: When

    @Test func itComesOnTimeAndEndsByItself() {
        let events = [event("Review", ten)]
        var alert = MeetingAlert()
        func isUp(_ seconds: TimeInterval) -> Bool {
            alert.look(in: events, at: ten + seconds, minutesBefore: 2)
            return !alert.events.isEmpty
        }
        #expect(!isUp(-121) && isUp(-120) && isUp(0) && isUp(179) && !isUp(180) && !isUp(181))
    }

    @Test func anOldOneIsNotNews() {
        let events = [event("Review", ten)]
        var fresh = MeetingAlert(), old = MeetingAlert()
        fresh.look(in: events, at: ten + 59, minutesBefore: 0)
        old.look(in: events, at: ten + 60, minutesBefore: 0)
        #expect(fresh.events.count == 1 && old.events.isEmpty)
        // Up before the Mac went to sleep, two minutes late after it.
        fresh.wake()
        fresh.look(in: events, at: ten + 120, minutesBefore: 0)
        #expect(fresh.events.isEmpty)
    }

    @Test func snoozedItComesBackAndDismissedItDoesNot() {
        let events = [event("Review", ten)]
        var alert = MeetingAlert()
        func isUp(_ seconds: TimeInterval) -> Bool {
            alert.look(in: events, at: ten + seconds, minutesBefore: 5)
            return !alert.events.isEmpty
        }
        #expect(isUp(-300) && alert.canWaitForTheStart(at: ten - 300))
        alert.snooze(untilTheStart: false, at: ten - 300)
        #expect(!isUp(-299) && alert.nextChange(in: events, after: ten - 299, minutesBefore: 5) == ten - 240 && isUp(-240))
        alert.snooze(untilTheStart: true, at: ten - 240)
        #expect(!isUp(-1) && isUp(0) && !alert.canWaitForTheStart(at: ten))
        // Snoozed at the last moment, it still comes back.
        #expect(isUp(170))
        alert.snooze(untilTheStart: false, at: ten + 170)
        #expect(!isUp(229) && isUp(230) && isUp(400) && !isUp(410))
        alert = MeetingAlert()
        #expect(isUp(-60))
        alert.dismiss()
        #expect(!isUp(-59) && !isUp(0) && alert.nextChange(in: events, after: ten - 59, minutesBefore: 5) == nil)
    }

    @Test func aMovedEventIsNewsAgain() {
        var moved = event("Standup", ten), alert = MeetingAlert()
        moved.occurrence = ten
        alert.look(in: [moved], at: ten, minutesBefore: 0)
        alert.dismiss()
        moved.start += 1800
        alert.look(in: [moved], at: ten + 1800, minutesBefore: 0)
        #expect(alert.events == [moved])
    }

    @Test func oneTimerWaitsForTheNextOneOnly() async throws {
        let clock = TestClock(ten - 3600), (model, _) = try await model([event("Review", ten), event("Later", ten + 7200)], clock)
        defer { model.stop() }
        preferences.values.compactOrder = []
        try await eventually("waits for the alert") { model.nextTurn == ten - 60 }
        clock.now = ten - 60
        model.turn()
        #expect(titles(model) == ["Review"] && model.nextTurn == ten, "Then by the minute, for the words")
        #expect(model.compact == nil && model.startingCall == nil, "The closed notch was not asked to show it")
        model.dismissAlert()
        #expect(titles(model).isEmpty && model.nextTurn == ten + 7140)
        preferences.values.calendarOptions.alert = .off
        try await eventually("nothing left to wait for") { !model.isWorking }
    }

    @Test func offItReadsNothing() async throws {
        preferences.values.compactOrder = []
        #expect(CalendarOptions().alert == .off)
        let reader = Events([event("Review", ten)]), start = ten, model = CalendarModel(preferences: preferences, reader: reader, clock: { start })
        model.start()
        defer { model.stop() }
        try await eventually("asks for access") { model.access == .granted }
        #expect(!model.isWorking && model.alert.events.isEmpty)
        #expect(await reader.reads == 0)
    }

    @Test func aClockSetByHandAndWakingSetTheTimerAgain() async throws {
        let clock = TestClock(ten - 7200), (model, _) = try await model([event("Review", ten), event("Lunch", ten + 7200)], clock)
        defer { model.stop() }
        preferences.values.compactOrder = []
        try await eventually("waits") { model.nextTurn == ten - 60 }
        clock.now = ten + 1200
        model.wake()
        try await eventually("reads again") { model.nextTurn == ten + 7140 }
        #expect(titles(model).isEmpty, "Slept through")
        clock.now = ten - 600
        NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
        try await eventually("the clock went back") { model.nextTurn == ten - 60 }
    }

    // MARK: Which

    @Test func onlyWhatSomebodyWaitsFor() {
        var options = CalendarOptions(), day = event("Holiday", ten), no = event("Demo", ten, call: true), office = event("Office", ten)
        (day.isAllDay, no.isDeclined, office.isFree) = (true, true, true)
        let own = event("Write", ten), call = event("Call", ten, call: true), people = event("Lunch", ten, guests: ["Ana"])
        func heard() -> [String] { [day, no, office, own, call, people].filter(options.alerts).map(\.title) }
        #expect(heard().isEmpty)
        options.alert = .atStart
        #expect(heard() == ["Write", "Call", "Lunch"])
        options.alertsFor = .meetings
        #expect(heard() == ["Call", "Lunch"])
    }

    @Test func hiddenSkippedAndLateOnesStayQuiet() async throws {
        let evening = event("Climbing", ten + 9 * 3600), review = event("Review", ten), clock = TestClock(ten)
        let (model, _) = try await model([review, evening], clock)
        defer { model.stop() }
        try await eventually("comes") { titles(model) == ["Review"] }
        #expect(model.canSkip(review))
        model.skip(review)
        #expect(titles(model).isEmpty)
        model.skip(review, false)
        #expect(titles(model) == ["Review"])
        preferences.values.hiddenCalendars = ["work"]
        try await eventually("hidden") { titles(model).isEmpty }
        preferences.values.hiddenCalendars = []
        clock.now = evening.start
        model.refresh()
        try await eventually("the evening") { titles(model) == ["Climbing"] }
        preferences.values.calendarOptions.keepsWorkingHours = true
        try await eventually("not in working hours") { titles(model).isEmpty }
    }

    @Test func joiningLeavesNothingOverTheCall() async throws {
        let call = event("Call", ten, call: true), next = event("Next", ten + 60)
        let (model, _) = try await model([call, next], TestClock(ten))
        defer { model.stop() }
        try await eventually("one card for both") { titles(model) == ["Call", "Next"] }
        model.join(call)
        #expect(titles(model).isEmpty)
    }

    // MARK: Windows

    private nonisolated static let laptop = NotchDisplay(id: 1, frame: CGRect(x: -4000, y: -4000, width: 1470, height: 956))
    private nonisolated static let monitor = NotchDisplay(id: 2, frame: CGRect(x: -8000, y: -4000, width: 2560, height: 1440))

    /// No window reaches the screen.
    private final class Desk {
        var displays = [laptop, monitor]
        var audience = DisplayUse.Audience.nobody
        var shown: [NSPanel] = []
    }

    private func windows(_ calendar: CalendarModel, _ desk: Desk) -> MeetingAlertWindows {
        TestWindows.refusesOtherProcesses
        return MeetingAlertWindows(calendar: calendar, preferences: preferences, displays: { desk.displays }, audience: { _ in desk.audience },
                                   escapeKey: EscapeKey(isAllowed: false), bring: { desk.shown.append($0) })
    }

    @Test func everyDisplayIsCoveredAndTheKeyboardStays() async throws {
        let clock = TestClock(ten), desk = Desk(), (model, _) = try await model([event("Review", ten)], clock)
        defer { model.stop() }
        try await eventually("comes") { titles(model) == ["Review"] }
        let windows = windows(model, desk)
        windows.look()
        #expect(windows.panels.map(\.panel.frame) == desk.displays.map(\.frame) && desk.shown.count == 2 && windows.card?.title == "Review")
        #expect(desk.shown.allSatisfy { !$0.canBecomeKey && !$0.canBecomeMain && $0.styleMask.contains(.nonactivatingPanel) && $0.sharingType == .none })
        #expect(desk.shown.allSatisfy { $0.ignoresMouseEvents }, "A click on its way belongs to the app in front")
        windows.settle()
        #expect(desk.shown.allSatisfy { !$0.ignoresMouseEvents })
        desk.displays = [Self.laptop]
        windows.look()
        #expect(windows.panels.map(\.display.id) == [1] && windows.panels.allSatisfy { !$0.panel.ignoresMouseEvents })
        // No timer of the calendar has to fire for the end.
        clock.now = ten + MeetingAlert.stay
        windows.look()
        #expect(windows.panels.isEmpty && windows.card == nil && !windows.isLooking)
    }

    @Test func othersSeeNothingAndInDoubtNoName() async throws {
        let desk = Desk(), (model, _) = try await model([event("Layoffs", ten, call: true, guests: ["Ana"])], TestClock(ten))
        defer { model.stop() }
        try await eventually("comes") { titles(model) == ["Layoffs"] }
        let windows = windows(model, desk)
        desk.audience = .others
        windows.look()
        #expect(desk.shown.isEmpty && windows.card == nil && windows.isLooking && model.compact?.leading == "Layoffs", "The closed notch says it as before")
        desk.audience = .unknown
        windows.look()
        let card = try #require(windows.card)
        #expect(windows.panels.count == 2 && card.title == "An event" && card.lines.isEmpty && card.call != nil && !card.spoken.contains("Layoffs"))
        desk.audience = .nobody
        windows.look()
        #expect(windows.card?.title == "Layoffs")
        desk.audience = .others
        windows.look()
        #expect(windows.panels.isEmpty && windows.card == nil)
        desk.audience = .nobody
        windows.look()
        windows.dismiss()
        #expect(windows.panels.isEmpty && !windows.isLooking && titles(model).isEmpty)
    }

    @Test func theCardCanBeReadAndPressed() throws {
        let events = [event("Review", ten, call: true, guests: ["You", "Ana", "Sam"])], card = try #require(MeetingAlertCard(events: events, now: ten - 240, showsDetails: true))
        let labels = AccessibilityTree.read(MeetingAlertView(card: card, canWaitForTheStart: true, isStill: true), size: Self.laptop.frame.size).map(\.label)
        for name in ["Dismiss", "Snooze 1 minute", "Snooze until the start", "Join the call"] { #expect(labels.contains(name), "\(labels)") }
        #expect(labels.contains("Review") || AccessibilityTree.read(MeetingAlertView(card: card, isStill: true), size: Self.laptop.frame.size).contains { $0.value == "Review" })
    }

    // MARK: Words

    @Test func theCardSaysWhenAndWithWhom() throws {
        #expect(MeetingAlertCard.when(ten, at: ten) == "Starts now" && MeetingAlertCard.when(ten, at: ten + 59) == "Starts now")
        #expect(MeetingAlertCard.when(ten, at: ten - 60) == "Starts \(NextEvent.spokenWait(60))" && MeetingAlertCard.when(ten, at: ten + 60).hasPrefix("Started "))
        func people(_ names: String...) -> String? { MeetingAlertCard.people(names.map { EventGuest(name: $0, answer: .yes) }) }
        #expect(people("You") == nil && people("You", "Ana") == "With Ana" && people("Ana", "Sam", "Leo") == "With Ana, Sam and Leo" && people("A", "B", "C", "D", "E") == "With A, B, C and 2 more")
        #expect(MeetingAlertCard.people([EventGuest(name: "Leo", answer: .no)]) == nil)
        let many = try #require(MeetingAlertCard(events: (0..<6).map { event("E\($0)", ten, call: $0 < 2) }, now: ten, showsDetails: true))
        let two = [event("A", ten, call: true), event("B", ten + 60)]
        #expect(many.when == "Start now" && MeetingAlertCard(events: two, now: ten, showsDetails: true)?.when == "The first starts now")
        #expect(MeetingAlertCard(events: two, now: ten, showsDetails: true)?.call == nil && MeetingAlertCard(events: two, now: ten, showsDetails: false)?.call == two[0])
        #expect(many.title == "6 events" && many.lines.count == 4 && many.more == 2 && many.call == nil)
    }

    @Test func aHostileInvitationStaysOneShortLine() {
        let text = "Pay\u{202E}now\u{7}\nhere\u{2028}" + String(repeating: "x", count: 100_000)
        let line = MeetingAlertCard.clean(text, limit: 160)
        #expect(line.hasPrefix("Paynow here xxx") && line.count <= 160 && line.hasSuffix("…"))
        #expect(MeetingAlertCard.clean("Family 👨‍👩‍👧 ❤️", limit: 40) == "Family 👨‍👩‍👧 ❤️")
        #expect(MeetingAlertCard.clean("a" + String(repeating: "\u{301}", count: 100_000), limit: 40).unicodeScalars.count <= 161)
    }

    // MARK: Time left

    @Test func theClosedNotchCanCountDownToTheEnd() async throws {
        let clock = TestClock(ten + 240), focus = event("Focus", ten - 3600, minutes: 300), review = event("Review", ten, minutes: 30, call: true)
        let (model, _) = try await model([focus, review], clock, alert: .off)
        defer { model.stop() }
        var said: [HUDEvent] = []
        model.warn = { said.append($0) }
        func text(_ minutes: Double) -> String? {
            clock.now = ten + minutes * 60
            model.turn()
            return model.compact?.text
        }
        #expect(text(11) == nil, "Quiet, as before")
        preferences.values.calendarOptions.showsTimeLeft = true
        #expect(text(11) == "19m left" && model.compact?.leading == "Review" && model.nextTurn == ten + 12 * 60)
        #expect(text(24) == "6m left" && said.isEmpty)
        #expect(text(25) == "5m left" && text(25.5) == "5m left" && said.map(\.text) == ["5m left"], "Once")
        #expect(text(30) == "3h 30m left" && model.compact?.leading == "Focus", "The block around it goes on")
        #expect(text(300) == nil)
    }

    @Test func joinedEarlyTheTimeLeftComesWithTheStart() async throws {
        preferences.values.calendarOptions.showsTimeLeft = true
        let clock = TestClock(ten - 60), review = event("Review", ten, minutes: 30, call: true), (model, _) = try await model([review], clock, alert: .off)
        defer { model.stop() }
        model.join(review)
        #expect(model.compact == nil && model.nextTurn == ten)
        clock.now = ten
        model.turn()
        #expect(model.compact?.text == "30m left" && model.compact?.needsAttention == false)
    }

    @Test func beforeMacOSAnswersTheTileSaysItIsLoading() {
        let model = CalendarModel(preferences: preferences, reader: Events([]))
        let items = AccessibilityTree.read(CalendarView(model: model, size: .half), size: CGSize(width: Theme.halfWidth, height: Theme.contentHeight))
        #expect(items.contains { $0.label.contains("Loading events") || $0.value.contains("Loading events") })
    }
}

private actor Events: EventReading {
    let found: [CalendarEvent]
    private(set) var reads = 0
    init(_ events: [CalendarEvent]) { found = events }
    func access() -> CalendarAccess { .granted }
    func requestAccess() async {}
    func calendars() async -> CalendarList {
        CalendarList(sources: [CalendarSource(id: "work", title: "Work", account: CalendarAccount(id: "", kind: .mac, title: "On this Mac"), color: .red)])
    }
    func events(in interval: DateInterval) async -> [CalendarEvent] {
        reads += 1
        return found.filter { $0.start < interval.end && $0.end > interval.start }
    }
    func add(_ event: NewEvent, to calendarID: String?) async throws {}
    func syncAccounts() async {}
}
