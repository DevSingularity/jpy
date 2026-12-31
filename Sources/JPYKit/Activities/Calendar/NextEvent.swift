import Foundation

enum NextEvent {
    static let grace: TimeInterval = 5 * 60
    /// A call is offered from a minute before it starts, and to people who are late for ten more.
    static let headsUp: TimeInterval = 60
    /// Time for a look in the mirror.
    static let lookAhead: TimeInterval = 3 * 60
    static let lateness: TimeInterval = 10 * 60

    /// The event worth announcing: about to start, or just started.
    static func due(in events: [CalendarEvent], at now: Date, notice: Int) -> CalendarEvent? {
        events.filter { counts($0) && $0.start > now - grace && $0.start <= now + TimeInterval(notice * 60) }
            .min { ($0.start, doubt($0), isAlone($0)) < ($1.start, doubt($1), isAlone($1)) }
    }

    static func wait(_ seconds: TimeInterval) -> String {
        guard seconds > 0 else { return "now" }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "in \(minutes)m" }
        return minutes % 60 == 0 ? "in \(minutes / 60)h" : "in \(minutes / 60)h \(minutes % 60)m"
    }

    static func spokenWait(_ seconds: TimeInterval) -> String {
        guard seconds > 0 else { return "now" }
        return "in \(spoken(seconds))"
    }

    static func spoken(_ seconds: TimeInterval) -> String {
        Duration.seconds((seconds / 60).rounded(.up) * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    /// The next timed event that has not started.
    static func upcoming(in events: [CalendarEvent], after now: Date) -> CalendarEvent? {
        events.filter { counts($0) && $0.start > now }.min { $0.start < $1.start }
    }

    /// Whether a row offers its call: it is running, or nothing else starts before it.
    static func offersCall(_ event: CalendarEvent, among events: [CalendarEvent], at now: Date) -> Bool {
        guard event.meeting != nil, isTimed(event), event.end > now else { return false }
        return event.start <= now || event.start == upcoming(in: events, after: now)?.start
    }

    static func isLive(_ event: CalendarEvent, at now: Date, notice: Int) -> Bool {
        isTimed(event) && event.end > now && event.start <= now + TimeInterval(notice * 60)
    }

    /// Running, or about to within the hour.
    static func canJoin(_ event: CalendarEvent, at now: Date) -> Bool {
        event.meeting != nil && isTimed(event) && event.end > now && event.start <= now + 3600
    }

    /// What one shortcut joins: the call whose start is nearest. The next one wins a tie.
    static func callToJoin(in events: [CalendarEvent], at now: Date) -> CalendarEvent? {
        events.filter { canJoin($0, at: now) }.min { a, b in
            (abs(a.start.timeIntervalSince(now)), b.start) < (abs(b.start.timeIntervalSince(now)), a.start)
        }
    }

    static func startingCall(in events: [CalendarEvent], at now: Date) -> CalendarEvent? {
        events.filter { isTimed($0) && $0.meeting != nil && $0.end > now && (-lateness...headsUp).contains($0.start.timeIntervalSince(now)) }
            .min { (doubt($0), abs($0.start.timeIntervalSince(now))) < (doubt($1), abs($1.start.timeIntervalSince(now))) }
    }

    /// Somebody or some place waits, and there is no call to join. A block of one's own time does not count.
    static func startingMeeting(in events: [CalendarEvent], at now: Date) -> CalendarEvent? {
        events.filter { counts($0) && $0.meeting == nil && ($0.shownPlace != nil || !$0.guests.isEmpty) && $0.end > now && abs($0.start.timeIntervalSince(now)) <= headsUp }
            .min { (doubt($0), $0.start) < (doubt($1), $1.start) }
    }

    /// When the closed notch next has something new to say. nil when nothing is coming.
    static func nextChange(in events: [CalendarEvent], after now: Date, notice: Int) -> Date? {
        if due(in: events, at: now, notice: notice) != nil || startingCall(in: events, at: now) != nil { return nextMinute(after: now) }
        return upcoming(in: events, after: now)?.start.addingTimeInterval(-TimeInterval(notice * 60))
    }

    /// Close enough to the end to say it once.
    static let lastCall: TimeInterval = 5 * 60

    /// The one that started last, so a meeting wins over the block of time around it.
    static func running(in events: [CalendarEvent], at now: Date) -> CalendarEvent? {
        events.filter { counts($0) && $0.start <= now && $0.end > now }.max { ($0.start, -doubt($0), $0.title) < ($1.start, -doubt($1), $1.title) }
    }

    static func left(_ seconds: TimeInterval) -> String {
        let minutes = max(Int((seconds / 60).rounded(.up)), 1)
        if minutes < 60 { return "\(minutes)m left" }
        return minutes % 60 == 0 ? "\(minutes / 60)h left" : "\(minutes / 60)h \(minutes % 60)m left"
    }

    static func nextMinute(after now: Date) -> Date {
        now + (60 - now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60))
    }

    /// Cut at a word when one ends near the limit, so both sides of the camera stay short.
    static func short(_ title: String, limit: Int = 14) -> String {
        guard title.count > limit else { return title }
        let cut = title.prefix(limit - 1)
        let word = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        let kept = word.count * 2 >= limit ? word : cut
        return kept.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) + "…"
    }

    /// Worth saying that it starts. Being at the office is not, nor is anything else that leaves the time free, unless there is a call.
    static func counts(_ event: CalendarEvent) -> Bool { isTimed(event) && (!event.isFree || event.meeting != nil) }

    /// When two overlap, the one the person said yes to comes first.
    private static func doubt(_ event: CalendarEvent) -> Int {
        switch event.answer {
        case .yes, nil: 0
        case .maybe: 1
        case .some(.none), .no: 2
        }
    }

    /// A block of focus time gives way to a meeting at the same time.
    private static func isAlone(_ event: CalendarEvent) -> Int { event.meeting == nil && event.guests.isEmpty ? 1 : 0 }

    private static func isTimed(_ event: CalendarEvent) -> Bool { !event.isAllDay && !event.isDeclined }
}
