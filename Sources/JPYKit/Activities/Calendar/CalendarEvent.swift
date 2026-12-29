import SwiftUI

struct CalendarEvent: Identifiable, Equatable, Sendable {
    /// EventKit's item identifier, shared by every occurrence of a repeating event.
    var item: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay = false
    var isRepeating = false
    var calendarID: String
    var color: Color

    var id: String { "\(item)/\(start.timeIntervalSinceReferenceDate)" }
}

struct CalendarSource: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var account: String
    var color: Color
}

enum CalendarAccess: Equatable {
    case notAsked, denied, restricted, writeOnly, granted
}
