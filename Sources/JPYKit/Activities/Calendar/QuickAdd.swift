import Foundation

struct NewEvent: Equatable, Sendable {
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
}

/// Turns "Lunch 1pm tomorrow" into an event. Without a day it lands on `day`, without a time it lasts all day.
enum QuickAdd {
    static func parse(_ text: String, on day: Date, now: Date, calendar: Calendar) -> NewEvent? {
        let found = matches(in: text)
        let clock = found.first(where: \.saysClock) ?? found.first { !$0.isNoon(calendar) }
        let date = found.first { $0 != clock && !$0.saysClock } ?? clock ?? found.first
        let title = title(from: text, without: [clock, date].compactMap { $0 })
        guard !title.isEmpty else { return nil }

        var base = calendar.startOfDay(for: day)
        if let date, !date.isOnlyClock { base = nextYearIfOver(date, now: now, calendar: calendar) }
        guard let clock else { return NewEvent(title: title, start: base, end: base, isAllDay: true) }

        let time = calendar.dateComponents([.hour, .minute], from: clock.date)
        guard let start = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: base) else { return nil }
        return NewEvent(title: title, start: start, end: start + (clock.duration > 0 ? clock.duration : 3600), isAllDay: false)
    }

    private struct Match: Equatable {
        var range: NSRange
        var text: String
        var date: Date
        var duration: TimeInterval

        var saysClock: Bool { text.contains(QuickAdd.clockPattern) }
        var isOnlyClock: Bool { text.wholeMatch(of: QuickAdd.onlyClockPattern) != nil }
        /// The detector answers noon when a phrase names a day but no time.
        func isNoon(_ calendar: Calendar) -> Bool { calendar.dateComponents([.hour, .minute], from: date) == DateComponents(hour: 12, minute: 0) }
    }

    private static let clockPattern = #/(?i)\d{1,2}[:.]\d{2}|\d{1,2}\s*(?:am|pm|a\.m|p\.m|h\b|uhr)|\bat\s+\d|\b(?:noon|midday|midnight)\b/#
    private static let onlyClockPattern = #/(?i)(?:\d{1,2}(?:[:.]\d{2})?|am|pm|a\.m\.?|p\.m\.?|at|from|to|until|noon|midday|midnight|[\s\-–,])+/#
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

    private static func matches(in text: String) -> [Match] {
        // The detector takes meals as part of the time, which would drop them from the title.
        // It also needs seconds for a pasted column of numbers, and nobody types an event this long.
        let masked = String(text.prefix(300)).replacing(#/(?i)\b(?:breakfast|brunch|lunch|dinner|supper)\b/#) { String(repeating: "x", count: $0.output.count) }
        let results = detector?.matches(in: masked, range: NSRange(masked.startIndex..., in: masked)) ?? []
        return results.compactMap { result in
            guard let date = result.date, let range = Range(result.range, in: masked) else { return nil }
            return Match(range: result.range, text: String(masked[range]), date: date, duration: result.duration)
        }
    }

    private static func title(from text: String, without matches: [Match]) -> String {
        let title = NSMutableString(string: text)
        for range in Set(matches.map(\.range)).sorted(by: { $0.location > $1.location }) { title.replaceCharacters(in: range, with: " ") }
        // The words that led to a date. Without a pattern, which takes seconds for a long paste.
        let joints: Set<String> = ["at", "on", "from", ",", "-", "–"]
        var words = (title as String).split(whereSeparator: \.isWhitespace).drop { joints.contains($0.lowercased()) }
        while words.count > 1, let last = words.last?.lowercased(), joints.contains(last) || last == "by" { words.removeLast() }
        return words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ", "))
    }

    /// "Dentist 12 Mar" typed in December means the coming March.
    private static func nextYearIfOver(_ match: Match, now: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: match.date)
        let isLongOver = day < now - 7 * 86400
        guard isLongOver, !match.text.contains(#/\d{4}/#) else { return day }
        return calendar.date(byAdding: .year, value: 1, to: day) ?? day
    }
}
