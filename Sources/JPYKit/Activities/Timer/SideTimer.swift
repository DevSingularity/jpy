import Foundation

/// A timer beside the main one. Never a focus round, of which there is one at a time.
struct SideTimer: Codable, Equatable, Identifiable {
    var id = UUID()
    var run: Countdown
}

/// Which of the timers.
enum TimerPlace: Hashable {
    /// The one that has always been there. Focus rounds run only here.
    case main
    case side(UUID)
    /// One more, while its length is being set.
    case new
}

/// A timer as Search lists it, to stop the right one.
struct ListedTimer: Equatable {
    var place: TimerPlace
    var name: String?
    /// "focus round" or "10 min timer".
    var kind: String
    var left: String

    var title: String { name.map { "“\($0)”" } ?? "the \(kind)" }
}

extension Countdown {
    /// What tells it apart from the others: its name, or how long it was set for.
    var label: String { name ?? kind ?? TimerFormat.length(duration) }

    /// nil for a plain timer.
    var kind: String? { session.map { $0.isFocus ? "Focus" : "Break" } }
}

extension TimerFormat {
    /// "10 min", "1h 30m" or "45 sec".
    static func length(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) sec" }
        if seconds % 60 != 0 { return clock(seconds) }
        return seconds < 3600 ? "\(seconds / 60) min" : total(seconds)
    }
}
