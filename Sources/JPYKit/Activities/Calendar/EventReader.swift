import EventKit
import SwiftUI

/// Keeps EventKit off the main thread and hands out plain values.
actor EventReader {
    private lazy var store = EKEventStore()

    nonisolated static var access: CalendarAccess {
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

    func calendars() -> [CalendarSource] {
        store.calendars(for: .event)
            .map { CalendarSource(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "Other", color: Self.color(of: $0)) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    func events(in interval: DateInterval) -> [CalendarEvent] {
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard let calendar = event.calendar, let start = event.startDate, let end = event.endDate, event.status != .canceled,
                  event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true
            else { return nil }
            let title = event.title ?? ""
            return CalendarEvent(item: event.calendarItemIdentifier, title: title.isEmpty ? "Untitled event" : title,
                                 start: start, end: end, isAllDay: event.isAllDay, isRepeating: event.hasRecurrenceRules,
                                 calendarID: calendar.calendarIdentifier, color: Self.color(of: calendar))
        }
    }

    private static func color(of calendar: EKCalendar) -> Color {
        calendar.cgColor.map { Color(cgColor: $0) } ?? Theme.secondary
    }
}
