import Foundation

/// What the closed notch says, and when that can change.
enum TaskGlance {
    static let titleLimit = 12
    /// How old a list may get while only the closed notch shows it.
    static let freshness: TimeInterval = 15 * 60

    /// The next task with a time today. Overdue ones are past being next.
    static func next(in items: [TaskItem], at now: Date, calendar: Calendar) -> TaskItem? {
        items.filter { item in
            guard case .time(let time) = item.due else { return false }
            return time >= now && calendar.isDate(time, inSameDayAs: now)
        }.min { ($0.due?.date ?? now) < ($1.due?.date ?? now) }
    }

    /// Cuts at a word when one ends in the second half, so it reads as a phrase.
    static func short(_ title: String) -> String {
        guard title.count > titleLimit else { return title }
        let cut = title.prefix(titleLimit + 1)
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= titleLimit / 2 { return String(cut[..<space]) }
        return title.prefix(titleLimit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// The next reload, due time or midnight, whichever comes first.
    static func nextWake(after now: Date, items: [TaskItem], calendar: Calendar) -> Date {
        let reload = now.addingTimeInterval(freshness)
        let midnight = DayStrip.shift(now, by: 1, calendar: calendar) ?? reload
        let due = next(in: items, at: now, calendar: calendar)?.due?.date.addingTimeInterval(1) ?? reload
        return max(min(reload, midnight, due), now.addingTimeInterval(1))
    }
}
