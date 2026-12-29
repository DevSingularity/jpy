import Foundation

/// A timer run as part of a focus round. Keeps its own length, so the timer you set stays put.
enum FocusSession: Codable, Equatable {
    case focus(minutes: Int)
    case rest(minutes: Int)

    static let limits = 60...3 * 3600

    var seconds: Int {
        switch self {
        case .focus(let minutes), .rest(let minutes): minutes * 60
        }
    }

    var isFocus: Bool {
        if case .focus = self { true } else { false }
    }
}

/// Finished focus rounds for one day.
struct FocusLog: Codable, Equatable {
    private(set) var day = Date.distantPast
    private(set) var rounds = 0

    func rounds(on date: Date, calendar: Calendar = .current) -> Int {
        calendar.isDate(day, inSameDayAs: date) ? rounds : 0
    }

    mutating func add(at date: Date, calendar: Calendar = .current) {
        rounds = rounds(on: date, calendar: calendar) + 1
        day = date
    }
}
