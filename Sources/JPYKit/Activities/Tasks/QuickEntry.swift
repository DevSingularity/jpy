import Foundation

/// Finds a date at the start or end of what was typed: "Call Maya tomorrow at 5pm", "Friday send invoice".
struct QuickEntry {
    let now: Date
    let calendar: Calendar

    private static let longestPhrase = 7
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let monthNames = ["january", "february", "march", "april", "may", "june", "july", "august",
                                     "september", "october", "november", "december"]

    /// The title keeps every word when no date is found, or when a date is all there is.
    func parse(_ text: String) -> TaskDraft {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        for count in stride(from: min(Self.longestPhrase, words.count - 1), to: 0, by: -1) {
            if let due = due(words.suffix(count)) { return TaskDraft(title: words.dropLast(count).joined(separator: " "), due: due) }
            if let due = due(words.prefix(count)) { return TaskDraft(title: words.dropFirst(count).joined(separator: " "), due: due) }
        }
        return TaskDraft(title: words.joined(separator: " "), due: nil)
    }

    /// Every word has to belong to the date.
    private func due(_ phrase: ArraySlice<String>) -> TaskDue? {
        var words = phrase.map { $0.lowercased().trimmingCharacters(in: .init(charactersIn: ",.")) }
        var hasLead = false
        if let first = words.first, ["on", "by", "due"].contains(first) {
            words.removeFirst()
            hasLead = true
        }
        guard !words.isEmpty else { return nil }
        if words.count == 3, words[0] == "in" { return offset(words[1], words[2]) }

        for split in 0...words.count {
            let (head, tail) = (Array(words[..<split]), Array(words[split...]))
            for (day, clock) in [(head, tail), (tail, head)] {
                let isSure = hasLead || !clock.isEmpty
                if clock.isEmpty, let day = self.day(day, isSure: isSure) {
                    return day.isTonight ? at(20, 0, on: day.date).map(TaskDue.time) : .day(day.date)
                }
                guard let time = time(clock) else { continue }
                if day.isEmpty { return next(time).map(TaskDue.time) }
                if let day = self.day(day, isSure: isSure) { return at(time.hour, time.minute, on: day.date).map(TaskDue.time) }
            }
        }
        return nil
    }

    private func offset(_ amount: String, _ unit: String) -> TaskDue? {
        guard let count = ["a", "an"].contains(amount) ? 1 : Int(amount), (1...999).contains(count) else { return nil }
        switch unit {
        case "minute", "minutes", "min", "mins": return .time(now.addingTimeInterval(Double(count) * 60))
        case "hour", "hours": return .time(now.addingTimeInterval(Double(count) * 3600))
        case "day", "days": return shift(count).map(TaskDue.day)
        case "week", "weeks": return shift(count * 7).map(TaskDue.day)
        default: return nil
        }
    }

    private func day(_ words: [String], isSure: Bool) -> (date: Date, isTonight: Bool)? {
        switch words.count {
        case 1:
            switch words[0] {
            case "today": return shift(0).map { ($0, false) }
            case "tonight": return shift(0).map { ($0, true) }
            case "tomorrow": return shift(1).map { ($0, false) }
            default: return weekday(words[0], isSure: isSure, skipsWeek: false).map { ($0, false) }
            }
        case 2 where words[0] == "next": return weekday(words[1], isSure: true, skipsWeek: true).map { ($0, false) }
        case 2: return (monthDay(words[0], words[1]) ?? monthDay(words[1], words[0])).map { ($0, false) }
        default: return nil
        }
    }

    /// Short names double as words ("sun", "sat"), so they need another hint that a date is meant.
    private func weekday(_ word: String, isSure: Bool, skipsWeek: Bool) -> Date? {
        guard let index = Self.weekdays.firstIndex(where: { $0 == word || (isSure && $0.prefix(3) == word) }) else { return nil }
        let today = calendar.component(.weekday, from: now) - 1
        let wait = (index - today + 6) % 7 + 1
        guard skipsWeek, let date = shift(wait), calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) else { return shift(wait) }
        return shift(wait + 7)
    }

    private func monthDay(_ dayWord: String, _ monthWord: String) -> Date? {
        guard let month = Self.months.firstIndex(of: monthWord) ?? Self.monthNames.firstIndex(of: monthWord),
              let day = Int(["st", "nd", "rd", "th"].first(where: dayWord.hasSuffix).map { String(dayWord.dropLast($0.count)) } ?? dayWord), (1...31).contains(day)
        else { return nil }
        // Month names are Gregorian, whatever calendar this Mac shows.
        let calendar = Calendar.gregorian(in: self.calendar.timeZone)
        let year = calendar.component(.year, from: now)
        let today = calendar.startOfDay(for: now)
        // 29 February can be eight years away.
        return (year...year + 8).lazy.compactMap { year -> Date? in
            let parts = DateComponents(calendar: calendar, year: year, month: month + 1, day: day)
            return parts.isValidDate ? calendar.date(from: parts) : nil
        }.first { $0 >= today }
    }

    private func time(_ words: [String]) -> (hour: Int, minute: Int)? {
        var words = words
        let hasAt = words.first == "at"
        if hasAt { words.removeFirst() }
        if words.count == 2, ["am", "pm"].contains(words[1]) { words = [words[0] + words[1]] }
        guard words.count == 1, var text = words.first else { return nil }
        if text == "noon" { return (12, 0) }
        let half = ["am", "pm"].first(where: text.hasSuffix)
        if let half { text.removeLast(half.count) }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        // A bare number is only a time after "at".
        guard hasAt || half != nil || parts.count == 2, (1...2).contains(parts.count),
              let hour = Int(parts[0]), parts[0].allSatisfy(\.isNumber),
              let minute = parts.count == 2 ? (parts[1].count == 2 ? Int(parts[1]) : nil) : 0, (0..<60).contains(minute) else { return nil }
        guard let half else { return (0..<24).contains(hour) ? (hour, minute) : nil }
        return (1...12).contains(hour) ? (hour % 12 + (half == "pm" ? 12 : 0), minute) : nil
    }

    private func next(_ time: (hour: Int, minute: Int)) -> Date? {
        guard let today = at(time.hour, time.minute, on: now), today <= now else { return at(time.hour, time.minute, on: now) }
        return shift(1).flatMap { at(time.hour, time.minute, on: $0) }
    }

    private func at(_ hour: Int, _ minute: Int, on day: Date) -> Date? { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) }
    private func shift(_ days: Int) -> Date? { DayStrip.shift(now, by: days, calendar: calendar) }
}
