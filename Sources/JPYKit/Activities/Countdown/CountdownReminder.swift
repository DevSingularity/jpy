import Foundation

/// Says once in the morning what is tomorrow or today.
enum CountdownReminder {
    /// Nobody reads a notice at midnight.
    static let hour = 9

    static func event(for items: [CountdownItem], today: WallDay) -> HUDEvent? {
        func due(_ days: Int) -> [CountdownItem] { items.filter { $0.target(today: today).number - today.number == days && !($0.countsUp && !$0.repeats && days == 0) } }
        let now = due(0)
        let (found, when) = now.isEmpty ? (due(1), "Tomorrow") : (now, "Today")
        guard let first = found.first else { return nil }
        let isEmoji = CountdownIcon.isEmoji(first.icon)
        let title = NextEvent.short([isEmoji ? first.icon : nil, first.title].compactMap { $0 }.joined(separator: " "), limit: 14)
        return HUDEvent(kind: .limit, symbol: isEmoji ? ActivityID.countdown.symbol : first.icon, tint: first.tint.color, level: nil,
                        text: found.count > 1 ? "\(when) +\(found.count - 1)" : when, leading: title)
    }

    /// `said` is the number of the last day it spoke. This morning when that has not passed or nothing was said yet, otherwise the next one.
    static func next(after now: Date, said: Int?, in zone: TimeZone) -> Date {
        let today = WallDay(now, in: zone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func morning(_ day: WallDay) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day.start(in: zone)) ?? day.start(in: zone) }
        return said == today.number ? morning(today.adding(1)) : max(now, morning(today))
    }
}
