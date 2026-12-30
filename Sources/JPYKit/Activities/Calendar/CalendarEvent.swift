import SwiftUI

struct CalendarEvent: Identifiable, Equatable, Sendable {
    /// EventKit's item identifier, shared by every occurrence of a repeating event.
    var item: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var isRepeating = false
    var isDeclined = false
    var calendarID: String
    var color: Color
    var meeting: MeetingLink?
    var place: String?
    var notes: String?
    var guests: [EventGuest] = []
    /// What the person said to an invitation. nil for their own events.
    var answer: EventGuest.Answer?
    /// Shown as free, like a working location or somebody else's holiday.
    var isFree = false
    /// The zone it was planned in, when that is not this Mac's.
    var zone: TimeZone?
    /// When this one of a series was planned at first. It stays the same once it is moved.
    var occurrence: Date?
    /// The same for every copy of one event, such as in a shared calendar and in one's own.
    var uid: String?

    private var planned: TimeInterval { (occurrence ?? start).timeIntervalSinceReferenceDate }
    var id: String { "\(item)/\(planned)" }
    fileprivate var copyKey: String? { uid.map { "\($0)/\(planned)" } }
    var isUnanswered: Bool { answer == EventGuest.Answer.none }
}

extension [CalendarEvent] {
    /// Each event once. The copy that knows what the person answered is the one to keep.
    func withoutCopies() -> [CalendarEvent] {
        let best = Dictionary(compactMap { event in event.copyKey.map { ($0, event) } }, uniquingKeysWith: { $0.answer == nil && $1.answer != nil ? $1 : $0 })
        return filter { event in event.copyKey.map { best[$0]?.id == event.id } ?? true }
    }
}

struct CalendarAccount: Hashable, Sendable {
    /// In the order settings lists them.
    enum Kind: Int, Sendable { case iCloud, google, other, exchange, mac, subscribed, birthdays }

    var id: String
    var kind: Kind
    var title: String
}

struct CalendarSource: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var account: CalendarAccount
    var color: Color
    var isWritable = true
}

struct CalendarList: Equatable, Sendable {
    var sources: [CalendarSource] = []
    /// Where macOS puts new events.
    var defaultID: String?

    var accounts: [CalendarAccount] {
        Set(sources.map(\.account)).sorted { ($0.kind.rawValue, $0.title) < ($1.kind.rawValue, $1.title) }
    }

    func sources(in account: CalendarAccount) -> [CalendarSource] { sources.filter { $0.account == account } }

    var defaultSource: CalendarSource? { sources.first { $0.id == defaultID } }

    /// The chosen calendar while it still exists and takes events, otherwise the system default.
    func destination(preferring id: String?) -> CalendarSource? {
        sources.first { $0.id == id && $0.isWritable } ?? defaultSource
    }
}

enum CalendarAccess: Equatable {
    case notAsked, denied, restricted, writeOnly, granted
}
