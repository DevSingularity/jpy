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
    private let status: @Sendable () -> EKAuthorizationStatus
    private var known: EKAuthorizationStatus?

    init(status: @escaping @Sendable () -> EKAuthorizationStatus = { EKEventStore.authorizationStatus(for: .event) }) { self.status = status }

    /// True once after the answer about access became another one, such as in System Settings after a refusal.
    func accessChanged() -> Bool {
        let now = status()
        defer { known = now }
        return known != nil && known != now
    }

    /// A store made before access was given can stay empty until jpy starts again, so it starts over.
    var current: EKEventStore {
        if accessChanged() { store.reset() }
        return store
    }

    enum Failure: LocalizedError {
        case noCalendar
        var errorDescription: String? { "No calendar takes new events. Choose one in Settings." }
    }

    func access() -> CalendarAccess {
        let now = status()
        // The first answer is remembered here, because nothing else is asked without access.
        if known == nil { known = now }
        switch now {
        case .notDetermined: return .notAsked
        case .restricted: return .restricted
        case .denied: return .denied
        case .writeOnly: return .writeOnly
        case .fullAccess: return .granted
        @unknown default: return .denied
        }
    }

    func requestAccess() async {
        // Declining is not an error, and the caller reads the resulting status either way.
        _ = try? await store.requestFullAccessToEvents()
        store.reset()
        known = status()
    }

    func calendars() -> CalendarList {
        let store = current, sources = store.calendars(for: .event)
            .map {
                CalendarSource(id: $0.calendarIdentifier, title: $0.title, account: Self.account(of: $0), color: Self.color(of: $0),
                               isWritable: $0.allowsContentModifications)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return CalendarList(sources: sources, defaultID: store.defaultCalendarForNewEvents?.calendarIdentifier)
    }

    func events(in interval: DateInterval) -> [CalendarEvent] {
        let store = current
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).compactMap(Self.event)
    }

    /// nil for one that was cancelled.
    static func event(_ event: EKEvent) -> CalendarEvent? {
        guard let calendar = event.calendar, let start = event.startDate, let end = event.endDate, event.status != .canceled
        else { return nil }
        let title = event.title ?? "", isInSeries = event.hasRecurrenceRules || event.isDetached
        let mine = event.attendees?.first(where: \.isCurrentUser)
        let answer = answer(mine?.participantStatus, isOrganizer: event.organizer?.isCurrentUser == true)
        return CalendarEvent(item: event.calendarItemIdentifier, title: title.isEmpty ? "Untitled event" : title,
                             start: start, end: end, isAllDay: event.isAllDay, isRepeating: isInSeries, isDeclined: answer == .no,
                             calendarID: calendar.calendarIdentifier, color: color(of: calendar),
                             meeting: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]),
                             place: event.location, notes: event.notes.map(EventNotes.cut), guests: event.attendees?.compactMap(guest) ?? [],
                             answer: answer, isFree: event.availability == .free, zone: event.isAllDay ? nil : event.timeZone,
                             occurrence: isInSeries ? event.occurrenceDate : nil, uid: event.calendarItemExternalIdentifier)
    }

    /// nil when there was nothing to answer.
    static func answer(_ status: EKParticipantStatus?, isOrganizer: Bool) -> EventGuest.Answer? {
        switch status {
        case nil: nil
        case .accepted, .completed, .inProcess: .yes
        case .tentative: .maybe
        case .declined: .no
        default: isOrganizer ? nil : EventGuest.Answer.none
        }
    }

    private static func guest(_ person: EKParticipant) -> EventGuest? {
        // Rooms are already in the place.
        guard person.participantType != .room, person.participantType != .resource else { return nil }
        let address = person.url.scheme?.lowercased() == "mailto" ? String(person.url.absoluteString.dropFirst("mailto:".count)) : nil
        guard let name = person.isCurrentUser ? "You" : person.name ?? address else { return nil }
        return EventGuest(name: name, answer: answer(person.participantStatus, isOrganizer: false) ?? .none)
    }

    func add(_ new: NewEvent, to calendarID: String?) throws {
        let store = current
        let chosen = calendarID.flatMap(store.calendar(withIdentifier:)).flatMap { $0.allowsContentModifications ? $0 : nil }
        guard let calendar = chosen ?? store.defaultCalendarForNewEvents else { throw Failure.noCalendar }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = new.title
        event.isAllDay = new.isAllDay
        event.startDate = new.start
        event.endDate = new.end
        do { try store.save(event, span: .thisEvent, commit: true) } catch {
            // An event that failed stays in the store and would go along with the next one.
            store.reset()
            throw error
        }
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
