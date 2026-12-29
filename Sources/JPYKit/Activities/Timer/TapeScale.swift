import Foundation

enum TimerUnit: Int, CaseIterable, Identifiable {
    case hour = 3600, minute = 60, second = 1

    var id: Int { rawValue }
    var name: String {
        switch self {
        case .hour: "Hours"
        case .minute: "Minutes"
        case .second: "Seconds"
        }
    }
    var symbol: String {
        switch self {
        case .hour: "h"
        case .minute: "m"
        case .second: "s"
        }
    }

    func component(of duration: Int) -> Int {
        self == .hour ? duration / 3600 : duration / rawValue % 60
    }
}

/// Maps time to the tape. The tape measures the whole duration, the unit only sets its zoom.
struct TapeScale: Equatable {
    var unit: TimerUnit

    /// Points between neighbouring units.
    var spacing: Double { unit == .hour ? 48 : 10 }
    /// Units between labels.
    var labelStep: Int { unit == .hour ? 1 : 5 }
    /// Ticks drawn inside one unit.
    var subdivisions: Int { unit == .hour ? 4 : 1 }

    private var longest: Double { Double(Countdown.longest) / Double(unit.rawValue) }

    func position(of seconds: Double) -> Double { seconds / Double(unit.rawValue) }

    /// Where the needle points after the tape moved. Dragging left reads higher numbers.
    func position(from duration: Int, draggedBy translation: Double) -> Double {
        min(max(position(of: Double(duration)) - translation / spacing, 0), longest)
    }

    /// Nearest whole step that keeps the smaller units, so dragging minutes leaves seconds alone.
    func snapped(_ position: Double, keeping duration: Int) -> Int {
        let rest = duration % unit.rawValue
        let most = (Countdown.longest - rest) / unit.rawValue
        let whole = Int((position - Double(rest) / Double(unit.rawValue)).rounded())
        return min(max(whole, 0), most) * unit.rawValue + rest
    }

    func stepped(_ duration: Int, by steps: Int) -> Int {
        let next = duration + steps * unit.rawValue
        return (0...Countdown.longest).contains(next) ? next : duration
    }

    func label(at index: Int) -> String {
        let seconds = index * unit.rawValue
        if seconds > 0, seconds % 3600 == 0 { return "\(seconds / 3600)h" }
        if unit == .second, seconds > 0, seconds % 60 == 0 { return "\(seconds / 60 % 60)m" }
        return "\(unit.component(of: seconds))"
    }
}
