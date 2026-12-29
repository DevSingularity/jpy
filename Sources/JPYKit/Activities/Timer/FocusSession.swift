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
