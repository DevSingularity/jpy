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

    var id: String { "\(item)/\(start.timeIntervalSinceReferenceDate)" }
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
