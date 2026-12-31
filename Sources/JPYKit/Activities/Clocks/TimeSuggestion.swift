import Foundation

/// Times that suit two people on the next days, around what is already planned.
enum TimeSuggestion {
    static let days = 3
    /// Looks no further than this for them.
    static let horizon = 14
    static let shortest: TimeInterval = 30 * 60
    private static let perDay = 2

    static func times(home: ClockPlace, them: ClockPlace, now: Date, busy: [DateInterval], calendar: Calendar = .current) -> [DateInterval] {
        var found: [[DateInterval]] = []
        for window in windows(from: now, in: home.timeZone) where found.count < days {
            let plan = DayPlan(window: window, home: home, them: them)
            let times = plan.overlap.flatMap { free(in: $0, after: now, busy: busy) }
                .filter { !isWeekend($0.start, in: home.timeZone, calendar) && !isWeekend($0.start, in: them.timeZone, calendar) }
                .sorted { $0.duration > $1.duration }.prefix(perDay).sorted()
            if !times.isEmpty { found.append(times) }
        }
        return found.flatMap { $0 }
    }

    /// Your days, from today on.
    static func windows(from now: Date, in zone: TimeZone) -> [DateInterval] {
        (0..<horizon).reduce(into: [ClockMath.day(of: now, in: zone)]) { days, _ in days.append(ClockMath.day(of: days[days.count - 1].end, in: zone)) }
    }

    /// What is left on whole quarters of an hour.
    private static func free(in span: DateInterval, after now: Date, busy: [DateInterval]) -> [DateInterval] {
        var start = max(span.start, now), result: [DateInterval] = []
        for event in busy.filter({ $0.end > span.start && $0.start < span.end }).sorted() + [DateInterval(start: span.end, duration: 0)] {
            let from = quarter(start, .up), to = quarter(min(event.start, span.end), .down)
            if to.timeIntervalSince(from) >= shortest { result.append(DateInterval(start: from, end: to)) }
            start = max(start, event.end)
        }
        return result
    }

    private static func quarter(_ date: Date, _ rule: FloatingPointRoundingRule) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / ClockMath.stepSeconds).rounded(rule) * ClockMath.stepSeconds)
    }

    private static func isWeekend(_ date: Date, in zone: TimeZone, _ calendar: Calendar) -> Bool {
        var calendar = calendar
        calendar.timeZone = zone
        return calendar.isDateInWeekend(date)
    }
}
