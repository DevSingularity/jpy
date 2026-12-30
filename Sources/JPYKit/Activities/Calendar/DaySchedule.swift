import Foundation

enum DayStrip {
    /// `count` days around `day`, or its whole week when that starts on a fixed weekday.
    static func days(for strip: CalendarOptions.Strip, showing day: Date, count: Int, calendar: Calendar) -> [Date] {
        guard let first = strip.firstWeekday else { return days(around: day, count: count, calendar: calendar) }
        let past = (calendar.component(.weekday, from: day) - first + 7) % 7
        return (0..<7).compactMap { shift(day, by: $0 - past, calendar: calendar) }
    }

    /// `count` days with `day` in the middle. Counts calendar days, which are not always 24 hours.
    static func days(around day: Date, count: Int, calendar: Calendar) -> [Date] {
        (0..<count).compactMap { shift(day, by: $0 - count / 2, calendar: calendar) }
    }

    /// The whole weeks that `day`'s month touches.
    static func month(of day: Date, firstWeekday: Int, calendar: Calendar) -> [[Date]] {
        guard let month = calendar.dateInterval(of: .month, for: day), let count = calendar.range(of: .day, in: .month, for: day)?.count else { return [] }
        let lead = (calendar.component(.weekday, from: month.start) - firstWeekday + 7) % 7
        return stride(from: 0, to: lead + count, by: 7).map { week in
            (0..<7).compactMap { shift(month.start, by: week + $0 - lead, calendar: calendar) }
        }
    }

    static func shift(_ day: Date, by days: Int, calendar: Calendar) -> Date? {
        calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: day)).map(calendar.startOfDay)
    }
}

/// One day's events in reading order.
struct DaySchedule: Equatable {
    let interval: DateInterval
    let events: [CalendarEvent]

    init(day: Date, events: [CalendarEvent], calendar: Calendar) {
        let interval = calendar.dateInterval(of: .day, for: day) ?? DateInterval(start: day, duration: 0)
        self.interval = interval
        self.events = events
            .filter { Self.touches($0, interval) }
            .sorted { a, b in
                let (aFills, bFills) = (Self.fills(a, interval), Self.fills(b, interval))
                if aFills != bFills { return aFills }
                return (a.start, a.end, a.title) < (b.start, b.end, b.title)
            }
    }

    /// Ending at midnight does not count as the next day, but an instant at midnight does.
    private static func touches(_ event: CalendarEvent, _ day: DateInterval) -> Bool {
        event.start < day.end && (event.end > day.start || event.start == day.start)
    }

    private static func fills(_ event: CalendarEvent, _ day: DateInterval) -> Bool {
        event.isAllDay || (event.start <= day.start && event.end >= day.end)
    }

    /// Up to three calendars for the dots in the strip.
    var dots: [CalendarEvent] {
        var seen: Set<String> = []
        return Array(events.filter { !$0.isDeclined && seen.insert($0.calendarID).inserted }.prefix(3))
    }

    /// Index of the first event below the line for now. nil when the day is not today.
    func nowIndex(at now: Date) -> Int? {
        guard now >= interval.start, now < interval.end else { return nil }
        return events.firstIndex { !Self.fills($0, interval) && $0.start > now } ?? events.count
    }

    /// There was something at a set time today, and all of it has ended.
    func isOver(at now: Date) -> Bool {
        let timed = events.filter { !Self.fills($0, interval) && !$0.isDeclined }
        return !timed.isEmpty && timed.allSatisfy { isPast($0, at: now) }
    }

    func isPast(_ event: CalendarEvent, at now: Date) -> Bool { event.end <= now || interval.end <= now }

    func timeText(for event: CalendarEvent, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        if Self.fills(event, interval) { return "All day" }
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
        if event.start < interval.start { return "Until \(event.end.formatted(time))" }
        if event.end > interval.end { return "From \(event.start.formatted(time))" }
        if event.end <= event.start { return event.start.formatted(time) }
        return (event.start..<event.end).formatted(
            Date.IntervalFormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
    }
}
