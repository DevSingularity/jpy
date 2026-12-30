import EventKit
import SwiftUI

protocol EventReading: Sendable {
    /// macOS can take a moment to answer.
    func access() async -> CalendarAccess
    func requestAccess() async
    func calendars() async -> CalendarList
    func events(in interval: DateInterval) async -> [CalendarEvent]
    func add(_ event: NewEvent, to calendarID: String?) async throws
    /// Asks macOS to sync its accounts. macOS decides if and when it does.
    func syncAccounts() async
}

/// Keeps EventKit off the main thread and hands out plain values.
actor EventReader: EventReading {
    private lazy var store = EKEventStore()

    enum Failure: LocalizedError {
        case noCalendar
        var errorDescription: String? { "No calendar takes new events. Choose one in Settings." }
    }

    func access() -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notAsked
        case .restricted: .restricted
        case .denied: .denied
        case .writeOnly: .writeOnly
        case .fullAccess: .granted
        @unknown default: .denied
        }
    }

    func requestAccess() async {
        // Declining is not an error, and the caller reads the resulting status either way.
        _ = try? await store.requestFullAccessToEvents()
        store.reset()
    }

    func calendars() -> CalendarList {
        let sources = store.calendars(for: .event)
            .map {
                CalendarSource(id: $0.calendarIdentifier, title: $0.title, account: Self.account(of: $0), color: Self.color(of: $0),
                               isWritable: $0.allowsContentModifications)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return CalendarList(sources: sources, defaultID: store.defaultCalendarForNewEvents?.calendarIdentifier)
    }

    func events(in interval: DateInterval) -> [CalendarEvent] {
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard let calendar = event.calendar, let start = event.startDate, let end = event.endDate, event.status != .canceled
            else { return nil }
            let title = event.title ?? ""
            return CalendarEvent(item: event.calendarItemIdentifier, title: title.isEmpty ? "Untitled event" : title,
                                 start: start, end: end, isAllDay: event.isAllDay, isRepeating: event.hasRecurrenceRules,
                                 isDeclined: event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } == true,
                                 calendarID: calendar.calendarIdentifier, color: Self.color(of: calendar),
                                 meeting: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]),
                                 place: event.location, notes: event.notes.map(EventNotes.cut), guests: event.attendees?.compactMap(Self.guest) ?? [])
        }
    }

    private static func guest(_ person: EKParticipant) -> EventGuest? {
        // Rooms are already in the place.
        guard person.participantType != .room, person.participantType != .resource else { return nil }
        let address = person.url.scheme?.lowercased() == "mailto" ? String(person.url.absoluteString.dropFirst("mailto:".count)) : nil
        guard let name = person.isCurrentUser ? "You" : person.name ?? address else { return nil }
        let answer: EventGuest.Answer = switch person.participantStatus {
        case .accepted, .completed, .inProcess: .yes
        case .tentative: .maybe
        case .declined: .no
        default: .none
        }
        return EventGuest(name: name, answer: answer)
    }

    func add(_ new: NewEvent, to calendarID: String?) throws {
        let chosen = calendarID.flatMap(store.calendar(withIdentifier:)).flatMap { $0.allowsContentModifications ? $0 : nil }
        guard let calendar = chosen ?? store.defaultCalendarForNewEvents else { throw Failure.noCalendar }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = new.title
        event.isAllDay = new.isAllDay
        event.startDate = new.start
        event.endDate = new.end
        try store.save(event, span: .thisEvent, commit: true)
    }

    func syncAccounts() { store.refreshSourcesIfNecessary() }

    private static func account(of calendar: EKCalendar) -> CalendarAccount {
        guard let source = calendar.source else { return CalendarAccount(id: "", kind: .other, title: "Other") }
        return account(id: source.sourceIdentifier, title: source.title, type: source.sourceType)
    }

    /// EventKit does not name the provider, so Google is recognised by the account title.
    static func account(id: String, title: String, type: EKSourceType) -> CalendarAccount {
        switch type {
        case .local: return CalendarAccount(id: id, kind: .mac, title: "On this Mac")
        case .birthdays: return CalendarAccount(id: id, kind: .birthdays, title: "Birthdays")
        case .subscribed: return CalendarAccount(id: id, kind: .subscribed, title: "Subscribed")
        case .exchange: return CalendarAccount(id: id, kind: .exchange, title: title)
        default: break
        }
        let name = title.lowercased()
        if name == "icloud" { return CalendarAccount(id: id, kind: .iCloud, title: title) }
        if name.contains("google") { return CalendarAccount(id: id, kind: .google, title: title) }
        if name.hasSuffix("@gmail.com") || name.hasSuffix("@googlemail.com") {
            return CalendarAccount(id: id, kind: .google, title: "Google (\(title))")
        }
        return CalendarAccount(id: id, kind: .other, title: title)
    }

    private static func color(of calendar: EKCalendar) -> Color {
        calendar.cgColor.map { Color(cgColor: $0) } ?? Theme.secondary
    }
}
