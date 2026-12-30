import Foundation

/// Which events the large alert is up for. It knows nothing of windows and is handed the time.
struct MeetingAlert: Equatable {
    /// After the start it ends by itself.
    static let stay: TimeInterval = 3 * 60
    /// Later than this it is old news, as after sleep.
    static let fresh: TimeInterval = 60
    static let snooze: TimeInterval = 60

    /// An event that is moved is news again.
    private struct Mark: Hashable {
        var event: CalendarEvent.ID
        var start: Date

        init(_ event: CalendarEvent) { (self.event, start) = (event.id, event.start) }
    }

    private(set) var events: [CalendarEvent] = []
    private var ended: Set<Mark> = []
    private var snoozed: [Mark: Date] = [:]

    private func due(_ event: CalendarEvent, minutesBefore: Int) -> Date {
        snoozed[Mark(event)] ?? event.start - TimeInterval(minutesBefore * 60)
    }

    mutating func look(in candidates: [CalendarEvent], at now: Date, minutesBefore: Int) {
        let up = Set(events.map(Mark.init))
        events = candidates.filter { event in
            let due = due(event, minutesBefore: minutesBefore), age = now.timeIntervalSince(max(due, event.start))
            return !ended.contains(Mark(event)) && now >= due && age < (up.contains(Mark(event)) ? Self.stay : Self.fresh)
        }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    /// When the next one comes, or what is up has new words or ends.
    func nextChange(in candidates: [CalendarEvent], after now: Date, minutesBefore: Int) -> Date? {
        let dues = candidates.filter { !ended.contains(Mark($0)) }.map { due($0, minutesBefore: minutesBefore) }.filter { $0 > now }
        return (dues + (events.isEmpty ? [] : [NextEvent.nextMinute(after: now)])).min()
    }

    func canWaitForTheStart(at now: Date) -> Bool { events.contains { $0.start > now + Self.snooze } }

    mutating func snooze(untilTheStart: Bool, at now: Date) {
        for event in events { snoozed[Mark(event)] = untilTheStart && event.start > now ? event.start : now + Self.snooze }
        events = []
    }

    mutating func dismiss() {
        ended.formUnion(events.map(Mark.init))
        events = []
    }

    /// What was up when the Mac went to sleep has to be news once more to stay.
    mutating func wake() { events = [] }
}

extension CalendarOptions {
    /// Whether the large alert is for this one. Hidden calendars, skipped events and working hours are looked at before.
    func alerts(_ event: CalendarEvent) -> Bool {
        alert.minutes != nil && NextEvent.counts(event) && (alertsFor == .all || event.meeting != nil || !event.guests.isEmpty)
    }
}
