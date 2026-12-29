import Foundation

struct ClockEntry: Equatable, Identifiable {
    let id: String
    let city: String
    let abbreviation: String
    let timeText: String
    let periodText: String?
    let dayOffset: Int
    let hourOffsetSeconds: Int
    let offsetLabel: String
    let minuteOfDay: Int
    let isWorkingHours: Bool
    let isLocal: Bool

    var dayOffsetLabel: String? {
        if dayOffset == 0 { return nil }
        return dayOffset > 0 ? "+\(dayOffset)" : "\(dayOffset)"
    }

    var dayFraction: Double {
        Double(min(max(minuteOfDay, 0), 1440)) / 1440.0
    }
}

enum ClockMath {
    static let maxOffsetMinutes = 24 * 60
    static let snapStepMinutes = 15
    static let workStartMinute = 9 * 60
    static let workEndMinute = 17 * 60

    static let workStartFraction = Double(workStartMinute) / 1440.0
    static let workEndFraction = Double(workEndMinute) / 1440.0

    static func shiftedDate(from now: Date, offsetMinutes: Int) -> Date {
        now.addingTimeInterval(TimeInterval(offsetMinutes * 60))
    }

    static func snap(minutes: Double, step: Int = snapStepMinutes, limit: Int = maxOffsetMinutes) -> Int {
        guard step > 0 else { return 0 }
        let rounded = (minutes / Double(step)).rounded() * Double(step)
        let clamped = min(max(rounded, Double(-limit)), Double(limit))
        return Int(clamped)
    }

    static func offsetSummary(minutes: Int) -> String {
        if minutes == 0 { return "Now" }
        let sign = minutes > 0 ? "+" : "-"
        let total = abs(minutes)
        let hours = total / 60
        let mins = total % 60
        if hours > 0 && mins > 0 { return "\(sign)\(hours)h \(mins)m" }
        if hours > 0 { return "\(sign)\(hours)h" }
        return "\(sign)\(mins)m"
    }

    static func hourDifferenceLabel(seconds: Int, isLocal: Bool) -> String {
        if isLocal { return "Local" }
        if seconds == 0 { return "Same" }
        let sign = seconds > 0 ? "+" : "-"
        let totalMinutes = abs(seconds) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 { return "\(sign)\(hours)h \(minutes)m" }
        if hours > 0 { return "\(sign)\(hours)h" }
        return "\(sign)\(minutes)m"
    }

    static func nextMinuteDelay(from date: Date) -> TimeInterval {
        let interval = date.timeIntervalSince1970
        let intoMinute = interval.truncatingRemainder(dividingBy: 60)
        let normalized = intoMinute < 0 ? intoMinute + 60 : intoMinute
        return max(0.05, 60 - normalized)
    }

    static func dayOffset(from local: TimeZone, to remote: TimeZone, at date: Date) -> Int {
        var localCal = Calendar(identifier: .gregorian)
        localCal.timeZone = local
        var remoteCal = Calendar(identifier: .gregorian)
        remoteCal.timeZone = remote

        let l = localCal.dateComponents([.year, .month, .day], from: date)
        let r = remoteCal.dateComponents([.year, .month, .day], from: date)

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let localDay = utcCal.date(from: l),
              let remoteDay = utcCal.date(from: r) else {
            return 0
        }
        return Int((remoteDay.timeIntervalSince(localDay) / 86_400).rounded())
    }

    static func entry(
        identifier: String,
        city: String? = nil,
        at date: Date,
        localTimeZone: TimeZone,
        isLocal: Bool = false,
        use24Hour: Bool = uses24HourClock()
    ) -> ClockEntry? {
        guard let zone = TimeZone(identifier: identifier) else { return nil }
        return entry(
            timeZone: zone,
            city: city ?? ClockZones.displayCity(for: identifier),
            at: date,
            localTimeZone: localTimeZone,
            isLocal: isLocal,
            use24Hour: use24Hour
        )
    }

    static func entry(
        timeZone zone: TimeZone,
        city: String,
        at date: Date,
        localTimeZone: TimeZone,
        isLocal: Bool = false,
        use24Hour: Bool = uses24HourClock()
    ) -> ClockEntry {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let components = cal.dateComponents([.hour, .minute], from: date)
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        let minuteOfDay = hour * 60 + minute
        let isWorking = minuteOfDay >= workStartMinute && minuteOfDay < workEndMinute

        let (timeText, periodText) = formatClock(hour: hour, minute: minute, use24Hour: use24Hour)
        let diffSeconds = zone.secondsFromGMT(for: date) - localTimeZone.secondsFromGMT(for: date)
        let offsetDays = isLocal ? 0 : dayOffset(from: localTimeZone, to: zone, at: date)
        let abbr = zone.abbreviation(for: date) ?? ""
        let cleanAbbr = abbr == "GMT+0" ? "GMT" : abbr

        return ClockEntry(
            id: zone.identifier,
            city: city,
            abbreviation: cleanAbbr,
            timeText: timeText,
            periodText: periodText,
            dayOffset: offsetDays,
            hourOffsetSeconds: diffSeconds,
            offsetLabel: hourDifferenceLabel(seconds: diffSeconds, isLocal: isLocal),
            minuteOfDay: minuteOfDay,
            isWorkingHours: isWorking,
            isLocal: isLocal
        )
    }

    static func formatClock(hour: Int, minute: Int, use24Hour: Bool) -> (time: String, period: String?) {
        let clampedHour = ((hour % 24) + 24) % 24
        let clampedMinute = ((minute % 60) + 60) % 60
        let minuteText = String(format: "%02d", clampedMinute)
        if use24Hour {
            return (String(format: "%02d:%@", clampedHour, minuteText), nil)
        }
        let period = clampedHour < 12 ? "AM" : "PM"
        let displayHour = clampedHour % 12 == 0 ? 12 : clampedHour % 12
        return ("\(displayHour):\(minuteText)", period)
    }

    static func uses24HourClock(locale: Locale = .current) -> Bool {
        let template = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? ""
        return !template.contains("a")
    }
}
