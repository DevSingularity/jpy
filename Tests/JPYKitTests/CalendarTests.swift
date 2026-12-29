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
}
