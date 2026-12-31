import Foundation

/// A focus round on its way to the calendar.
struct FinishedRound: Codable, Equatable, Sendable {
    var name: String?
    var start: Date
    var end: Date
    /// The calendar was asked to take it. After a crash nobody knows whether it did.
    var isSent = false

    var title: String { name ?? "Focus" }
}

enum RoundName {
    static let limit = 80

    /// Typed, or taken from a task somebody else may have written. nil when nothing can be seen in it.
    static func clean(_ text: String) -> String? { UntrustedText.line(text, limit: limit) }
}

/// Why a round is not in the calendar. It counts all the same.
enum RoundFailure: Error, Equatable {
    case noAccess, calendarGone, refused, unsure

    var line: String { self == .unsure ? "Maybe not in your calendar" : "Not in your calendar" }

    var reason: String {
        switch self {
        case .noAccess: "jpy may not add events."
        case .calendarGone: "jpy cannot find the calendar you chose."
        case .refused: "The calendar did not take the event."
        case .unsure: "jpy quit while it added the last round. Look in Calendar whether it is there."
        }
    }
}
