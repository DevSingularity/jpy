import Foundation

struct ClockEntry: Equatable, Identifiable {
    let id: String
    let name: String
    let timeText: String
    let periodText: String?
    /// Set when the calendar day differs from yours: "Thu".
    let otherDay: String?
    let offsetLabel: String
    let minuteOfDay: Int
    let hours: WorkingHours

    var isWorkingHours: Bool { hours.contains(minute: minuteOfDay) }
    var spokenTime: String { [timeText, periodText].compactMap { $0 }.joined(separator: " ") }
}

enum ClockMath {
    static let step = 15
    static let stepSeconds = TimeInterval(step * 60)

    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    static func minuteOfDay(_ date: Date, in zone: TimeZone) -> Int {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down)) + zone.secondsFromGMT(for: date)
        return ((seconds % 86_400) + 86_400) % 86_400 / 60
    }

    /// Calendar days from one zone to the other at the same moment. Across the date line this can be 2.
    static func dayOffset(from local: TimeZone, to remote: TimeZone, at date: Date) -> Int {
        dayNumber(date, in: remote) - dayNumber(date, in: local)
    }

    static func dayNumber(_ date: Date, in zone: TimeZone) -> Int {
        Int(((date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))) / 86_400).rounded(.down))
    }

    static func gap(from local: TimeZone, to remote: TimeZone, at date: Date) -> Int {
        remote.secondsFromGMT(for: date) - local.secondsFromGMT(for: date)
    }

    /// "10h 30m"
    static func duration(seconds: Int) -> String {
        let minutes = abs(seconds) / 60
        let parts = [minutes / 60 > 0 ? "\(minutes / 60)h" : nil, minutes % 60 > 0 ? "\(minutes % 60)m" : nil]
        return parts.compactMap { $0 }.joined(separator: " ")
    }

    static func offsetLabel(seconds: Int) -> String {
        seconds == 0 ? "Same" : (seconds > 0 ? "+" : "-") + duration(seconds: seconds)
    }

    static func nextMinuteDelay(from date: Date) -> TimeInterval {
        let into = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        return max(0.01, 60 - (into < 0 ? into + 60 : into))
    }

    /// The nearest quarter of an hour inside the day. Steps count from midnight, so they fit every zone and a 23 or 25 hour day.
    static func snap(_ date: Date, in day: DateInterval) -> Date {
        let steps = (date.timeIntervalSince(day.start) / stepSeconds).rounded()
        let last = (day.duration / stepSeconds).rounded(.up) - 1
        return day.start.addingTimeInterval(min(max(steps, 0), last) * stepSeconds)
    }

    static func day(of date: Date, in zone: TimeZone) -> DateInterval {
        calendar(zone).dateInterval(of: .day, for: date) ?? DateInterval(start: date, duration: 86_400)
    }

    static func entry(for place: ClockPlace, at date: Date, localTimeZone: TimeZone, format: ClockFormat) -> ClockEntry {
        let zone = place.timeZone
        let minute = minuteOfDay(date, in: zone)
        let parts = format.parts(minute: minute)
        return ClockEntry(
            id: place.id,
            name: place.displayName,
            timeText: parts.time,
            periodText: parts.period,
            otherDay: dayOffset(from: localTimeZone, to: zone, at: date) == 0 ? nil : format.weekday(date, in: zone),
            offsetLabel: offsetLabel(seconds: gap(from: localTimeZone, to: zone, at: date)),
            minuteOfDay: minute,
            hours: place.workingHours
        )
    }
}

struct ClockFormat: Equatable {
    var uses24Hour: Bool
    var locale = Locale.current

    func parts(minute: Int) -> (time: String, period: String?) {
        let hour = minute / 60 % 24
        let minutes = String(format: "%02d", minute % 60)
        if uses24Hour { return (String(format: "%02d:", hour) + minutes, nil) }
        return ("\(hour % 12 == 0 ? 12 : hour % 12):\(minutes)", hour < 12 ? "AM" : "PM")
    }

    func time(minute: Int) -> String {
        let parts = parts(minute: minute)
        return [parts.time, parts.period].compactMap { $0 }.joined(separator: " ")
    }

    func time(_ date: Date, in zone: TimeZone) -> String { time(minute: ClockMath.minuteOfDay(date, in: zone)) }

    /// Names the zone on both ends when the clocks change in between, or "1:30 AM to 1:30 AM" would make no sense.
    func range(_ interval: DateInterval, in zone: TimeZone) -> String {
        let changes = zone.secondsFromGMT(for: interval.start) != zone.secondsFromGMT(for: interval.end)
        return [interval.start, interval.end].map { date in
            time(date, in: zone) + (changes ? " " + zoneName(date, in: zone) : "")
        }.joined(separator: " to ")
    }

    private func zoneName(_ date: Date, in zone: TimeZone) -> String {
        zone.localizedName(for: zone.isDaylightSavingTime(for: date) ? .shortDaylightSaving : .shortStandard, locale: locale) ?? ""
    }

    func ranges(_ intervals: [DateInterval], in zone: TimeZone) -> String {
        intervals.map { range($0, in: zone) }.joined(separator: " and ")
    }

    func weekday(_ date: Date, in zone: TimeZone) -> String { text(date, in: zone, .dateTime.weekday(.abbreviated)) }
    func day(_ date: Date, in zone: TimeZone) -> String { text(date, in: zone, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }

    /// Today, Tomorrow or the date.
    func relativeDay(_ date: Date, in zone: TimeZone, now: Date) -> String {
        switch ClockMath.dayNumber(date, in: zone) - ClockMath.dayNumber(now, in: zone) {
        case 0: "Today"
        case 1: "Tomorrow"
        default: day(date, in: zone)
        }
    }

    private func text(_ date: Date, in zone: TimeZone, _ style: Date.FormatStyle) -> String {
        var style = style.locale(locale)
        style.timeZone = zone
        return date.formatted(style)
    }

    static func systemUses24Hour(locale: Locale = .current) -> Bool {
        !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "").contains("a")
    }
}
