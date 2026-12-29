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
    /// Missing in logs saved before jpy kept it.
    private var seconds: Int?

    func rounds(on date: Date, calendar: Calendar = .current) -> Int {
        calendar.isDate(day, inSameDayAs: date) ? rounds : 0
    }

    func seconds(on date: Date, calendar: Calendar = .current) -> Int {
        rounds(on: date, calendar: calendar) > 0 ? seconds ?? 0 : 0
    }

    mutating func add(_ length: Int, at date: Date, calendar: Calendar = .current) {
        seconds = seconds(on: date, calendar: calendar) + length
        rounds = rounds(on: date, calendar: calendar) + 1
        day = date
    }
}
