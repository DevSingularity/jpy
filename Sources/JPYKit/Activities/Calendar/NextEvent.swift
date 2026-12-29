import Foundation

enum NextEvent {
    static let notice: TimeInterval = 15 * 60
    static let grace: TimeInterval = 5 * 60

    /// "in 5m" before the start, "now" just after it, nil otherwise.
    static func text(for events: [CalendarEvent], at now: Date) -> String? {
        let waits = events.filter { !$0.isAllDay }.map { $0.start.timeIntervalSince(now) }
        return waits.filter { $0 > -grace && $0 <= notice }.min().map(wait)
    }

    static func wait(_ seconds: TimeInterval) -> String {
        guard seconds > 0 else { return "now" }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "in \(minutes)m" }
        return minutes % 60 == 0 ? "in \(minutes / 60)h" : "in \(minutes / 60)h \(minutes % 60)m"
    }

    /// The next timed event that has not started.
    static func upcoming(in events: [CalendarEvent], after now: Date) -> CalendarEvent? {
        events.filter { !$0.isAllDay && $0.start > now }.min { $0.start < $1.start }
    }

    /// Whether a row offers its call: it is running, or nothing else starts before it.
    static func offersCall(_ event: CalendarEvent, among events: [CalendarEvent], at now: Date) -> Bool {
        guard event.meeting != nil, !event.isAllDay, event.end > now else { return false }
        return event.start <= now || event.start == upcoming(in: events, after: now)?.start
    }

    static func isLive(_ event: CalendarEvent, at now: Date) -> Bool {
        !event.isAllDay && event.end > now && event.start.timeIntervalSince(now) <= notice
    }
}
