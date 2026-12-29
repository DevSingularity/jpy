import Foundation
import Testing
@testable import JPYKit

@Suite struct CalendarTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false, repeating: Bool = false) -> CalendarEvent {
        CalendarEvent(item: title, title: title, start: start, end: end, isAllDay: allDay, isRepeating: repeating, calendarID: "a", color: .red)
    }

    func schedule(_ day: Int, _ events: [CalendarEvent]) -> DaySchedule {
        DaySchedule(day: at(day, 12), events: events, calendar: calendar)
    }

    @Test func stripCrossesDaylightSaving() {
        // Clocks go forward on 8 March 2026 in New York.
        let days = DayStrip.days(around: at(8, 15), count: 5, calendar: calendar)
        #expect(days == [at(6), at(7), at(8), at(9), at(10)])
        #expect(days[3].timeIntervalSince(days[2]) == 23 * 3600)
    }

    @Test func stripSurvivesAMissingMidnight() {
        // Santiago skips midnight on 6 September 2026.
        var santiago = calendar
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!
        let noon = santiago.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 12))!
        let days = DayStrip.days(around: noon, count: 5, calendar: santiago)
        #expect(days.map { santiago.component(.day, from: $0) } == [4, 5, 6, 7, 8])
        #expect(days.allSatisfy { santiago.startOfDay(for: $0) == $0 })
    }

    @Test func shortDayKeepsItsLastHour() {
        let late = event("Late", at(8, 23), at(8, 23, 30))
        #expect(schedule(8, [late]).events.count == 1)
        #expect(schedule(9, [late]).events.isEmpty)
    }

    @Test func allDayComesFirstThenByStart() {
        let events = [event("B", at(10, 14), at(10, 15)), event("A", at(10, 9), at(10, 10)), event("Trip", at(10), at(10, 23, 59), allDay: true)]
        #expect(schedule(10, events).events.map(\.title) == ["Trip", "A", "B"])
    }

    @Test func multiDayEventReadsRightOnEachDay() {
        let trip = event("Trip", at(10, 9), at(12, 17))
        let locale = Locale(identifier: "en_GB")
        func text(_ day: Int) -> String { schedule(day, [trip]).timeText(for: trip, locale: locale, timeZone: calendar.timeZone) }
        #expect(schedule(9, [trip]).events.isEmpty)
        #expect(text(10) == "From 9:00")
        #expect(text(11) == "All day")
        #expect(text(12) == "Until 17:00")
        #expect(schedule(13, [trip]).events.isEmpty)
    }

    @Test func endingAtMidnightStaysOnItsDay() {
        let party = event("Party", at(10, 20), at(11))
        #expect(schedule(10, [party]).events.count == 1)
        #expect(schedule(11, [party]).events.isEmpty)
    }

    @Test func timesFollowTheLocale() {
        let lunch = event("Lunch", at(10, 13), at(10, 14))
        let day = schedule(10, [lunch])
        #expect(day.timeText(for: lunch, locale: Locale(identifier: "en_US"), timeZone: calendar.timeZone).contains("PM"))
        #expect(day.timeText(for: lunch, locale: Locale(identifier: "de_DE"), timeZone: calendar.timeZone).contains("13:00"))
    }

    @Test func nowLineSitsAfterStartedEvents() {
        let day = schedule(10, [event("All", at(10), at(10, 23, 59), allDay: true), event("Past", at(10, 8), at(10, 9)),
                                event("Running", at(10, 9), at(10, 11)), event("Next", at(10, 12), at(10, 13))])
        #expect(day.nowIndex(at: at(10, 10)) == 3)
        #expect(day.nowIndex(at: at(10, 20)) == 4)
        #expect(day.nowIndex(at: at(11, 10)) == nil)
        #expect(day.events.map { day.isPast($0, at: at(10, 10)) } == [false, true, false, false])
    }

    @Test func compactTextCountsDown() {
        let events = [event("Call", at(10, 10), at(10, 11)), event("Holiday", at(10), at(10, 23, 59), allDay: true)]
        #expect(NextEvent.text(for: events, at: at(10, 9, 44)) == nil)
        #expect(NextEvent.text(for: events, at: at(10, 9, 45)) == "in 15m")
        #expect(NextEvent.text(for: events, at: at(10, 9, 55) + 20) == "in 5m")
        #expect(NextEvent.text(for: events, at: at(10, 10)) == "now")
        #expect(NextEvent.text(for: events, at: at(10, 10, 5)) == nil)
    }

    @Test func eventLinksNameTheOccurrence() {
        let once = event("AB-1", at(10, 9), at(10, 10))
        #expect(CalendarLinks.url(for: once)?.absoluteString == "ical://ekevent/AB-1?method=show&options=more")
        let weekly = event("AB-1", at(10, 9), at(10, 10), repeating: true)
        #expect(CalendarLinks.url(for: weekly)?.absoluteString == "ical://ekevent/20260310T130000Z/AB-1?method=show&options=more")
    }

    @MainActor @Test func hiddenCalendarsDisappear() {
        let preferences = Preferences(defaults: nil)
        let model = CalendarModel(preferences: preferences)
        model.loadDemo()
        #expect(model.compact?.text == "in 5m")
        preferences.values.hiddenCalendars = ["work"]
        #expect(model.compact == nil)
        #expect(model.schedule(for: model.selectedDay)?.events.contains { $0.calendarID == "work" } == false)
    }

    // MARK: Calls

    private func call(_ text: String) -> MeetingLink? { MeetingLink.find(in: [text]) }

    @Test(arguments: [
        ("Join https://us02web.zoom.us/j/123456?pwd=abc now", "Zoom"),
        ("https://meet.google.com/abc-defg-hij", "Google Meet"),
        ("<a href=\"https://teams.microsoft.com/l/meetup-join/19%3ameeting/0?context=x\">Join</a>", "Teams"),
        ("https://teams.live.com/meet/9312345?p=abc", "Teams"),
        ("https://acme.webex.com/acme/j.php?MTID=m1", "Webex"),
        ("https://acme.webex.com/meet/ana", "Webex"),
        ("https://eur01.safelinks.protection.outlook.com/?url=https%3A%2F%2Fzoom.us%2Fj%2F1&data=x", "Zoom"),
    ])
    func findsCalls(text: String, service: String) { #expect(call(text)?.service == service) }

    @Test(arguments: [
        "http://zoom.us/j/123", "https://zoom.us.evil.com/j/123", "https://notzoom.us/j/123", "https://zoom.us@evil.com/j/123",
        "https://zoom.us/u/abc", "https://support.zoom.us/hc/en-us", "https://teams.microsoft.com/meetingOptions/?id=1",
        "https://acme.webex.com/acme/globalcallin.php?MTID=1", "https://meet.google.com/", "https://tel.meet/abc-defg-hij?pin=1",
        "https://a.safelinks.protection.outlook.com/?url=https%3A%2F%2Fevil.com%2Fj%2F1", "zoommtg://zoom.us/join?confno=1",
    ])
    func ignoresEverythingElse(text: String) { #expect(call(text) == nil) }

    @Test func linkFieldWinsOverNotes() {
        let link = MeetingLink.find(in: [nil, "Room 4", "https://zoom.us/u/list https://zoom.us/j/9 https://meet.google.com/abc-defg-hij"])
        #expect(link?.url.absoluteString == "https://zoom.us/j/9")
    }

    @Test func callIsOfferedForCurrentAndNext() {
        func call(_ title: String, _ start: Date, _ end: Date) -> CalendarEvent {
            var event = event(title, start, end)
            event.meeting = MeetingLink(url: URL(string: "https://zoom.us/j/1")!, service: "Zoom")
            return event
        }
        let events = [call("Over", at(10, 8), at(10, 9)), call("Running", at(10, 9), at(10, 11)), call("Next", at(10, 12), at(10, 13)), call("Later", at(10, 14), at(10, 15))]
        #expect(events.map { NextEvent.offersCall($0, among: events, at: at(10, 10)) } == [false, true, true, false])
        #expect(NextEvent.wait(7200) == "in 2h")
        #expect(NextEvent.wait(8000) == "in 2h 14m")
    }

    // MARK: Quick add

    /// The system detector reads relative days from the real clock.
    private func add(_ text: String, on day: Date? = nil) -> NewEvent? {
        QuickAdd.parse(text, on: day ?? Date(), now: Date(), calendar: .current)
    }

    private func today(plus days: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        let day = DayStrip.shift(Date(), by: days, calendar: .current)!
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    @Test(arguments: ["Lunch 1pm tomorrow", "Lunch at 1pm tomorrow", "Lunch tomorrow at 1pm", "tomorrow 1pm Lunch"])
    func readsTitleDayAndTime(text: String) {
        #expect(add(text) == NewEvent(title: "Lunch", start: today(plus: 1, 13), end: today(plus: 1, 14), isAllDay: false))
    }

    @Test func joinsADayAndTimeWrittenApart() {
        #expect(add("Lunch 1pm with Sam tomorrow") == NewEvent(title: "Lunch with Sam", start: today(plus: 1, 13), end: today(plus: 1, 14), isAllDay: false))
    }

    @Test func rangeSetsTheEnd() {
        let event = add("Standup 9:30-9:45 tomorrow")
        #expect(event?.title == "Standup")
        #expect(event?.end == today(plus: 1, 9, 45))
    }

    @Test func noTimeMeansAllDay() {
        #expect(add("Conference tomorrow") == NewEvent(title: "Conference", start: today(plus: 1), end: today(plus: 1), isAllDay: true))
        #expect(add("Lunch 12pm tomorrow")?.isAllDay == false)
        #expect(add("Lunch tomorrow at noon")?.start == today(plus: 1, 12))
    }

    @Test func timeAloneLandsOnTheChosenDay() {
        #expect(add("Call Ana 3pm", on: today(plus: 4))?.start == today(plus: 4, 15))
        #expect(add("Buy 3 apples", on: today(plus: 4)) == NewEvent(title: "Buy 3 apples", start: today(plus: 4), end: today(plus: 4), isAllDay: true))
        #expect(add("Dentist 12 March 2031 at 13:00")?.start == Calendar.current.date(from: DateComponents(year: 2031, month: 3, day: 12, hour: 13)))
    }

    @Test func nothingToSaveWithoutATitle() {
        #expect(add("") == nil)
        #expect(add("1pm tomorrow") == nil)
    }

    // MARK: Accounts and loading

    @Test func accountsNameTheirProvider() {
        #expect(EventReader.account(id: "1", title: "ana@gmail.com", type: .calDAV).kind == .google)
        #expect(EventReader.account(id: "2", title: "iCloud", type: .calDAV).kind == .iCloud)
        #expect(EventReader.account(id: "3", title: "ana@work.com", type: .calDAV).title == "ana@work.com")
        #expect(EventReader.account(id: "4", title: "Default", type: .local).title == "On this Mac")
    }

    @MainActor @Test func newEventsGoToAWritableCalendar() {
        let model = CalendarModel(preferences: Preferences(defaults: nil))
        model.loadDemo()
        #expect(model.list?.destination(preferring: "work")?.id == "work")
        #expect(model.list?.destination(preferring: "birthdays")?.id == "home")
        #expect(model.list?.destination(preferring: "gone")?.id == "home")
    }

    @MainActor @Test func loadingEndsWhileChangesKeepArriving() async throws {
        let model = CalendarModel(preferences: Preferences(defaults: nil), reader: SlowReader())
        model.setVisible(true)
        #expect(model.schedule(for: model.selectedDay) == nil)
        // Refreshes arrive faster than a read finishes.
        for _ in 0..<20 {
            model.refresh()
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.schedule(for: model.selectedDay) != nil)

        model.setVisible(false)
        #expect(model.schedule(for: model.selectedDay) == nil)
        model.setVisible(true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.schedule(for: model.selectedDay) != nil)
        model.stop()
    }

    @MainActor @Test func failedSaveKeepsTheText() async throws {
        let model = CalendarModel(preferences: Preferences(defaults: nil), reader: SlowReader())
        model.setVisible(true)
        model.draft = .init(text: "Lunch 1pm")
        model.saveDraft()
        for _ in 0..<300 where model.draft?.failure == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.draft?.text == "Lunch 1pm")
        #expect(model.draft?.failure != nil && model.draft?.isSaving == false)
    }
}

private struct SlowReader: EventReading {
    var access: CalendarAccess { .granted }
    func requestAccess() async {}
    func calendars() async -> CalendarList { CalendarList() }
    func events(in interval: DateInterval) async -> [CalendarEvent] {
        try? await Task.sleep(for: .milliseconds(25))
        return []
    }
    func add(_ event: NewEvent, to calendarID: String?) async throws { throw EventReader.Failure.noCalendar }
    func syncAccounts() async {}
}
