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
    var limits = 0...Countdown.longest

    /// Points between neighbouring units.
    var spacing: Double { unit == .hour ? 48 : 10 }
    /// Units between labels.
    var labelStep: Int { unit == .hour ? 1 : 5 }
    /// Ticks drawn inside one unit.
    var subdivisions: Int { unit == .hour ? 4 : 1 }

    func position(of seconds: Double) -> Double { seconds / Double(unit.rawValue) }

    /// Half a point is the least that shows, so the tape is not drawn again for less.
    func stop(near position: Double) -> Double { (position * spacing * 2).rounded() / (spacing * 2) }

    /// Where the needle points after the tape moved. Dragging left reads higher numbers.
    func position(from duration: Int, draggedBy translation: Double) -> Double {
        min(max(position(of: Double(duration)) - translation / spacing, position(of: Double(limits.lowerBound))),
            position(of: Double(limits.upperBound)))
    }

    /// Nearest whole step that keeps the smaller units, so dragging minutes leaves seconds alone.
    func snapped(_ position: Double, keeping duration: Int) -> Int {
        let rest = duration % unit.rawValue
        let least = Int((Double(limits.lowerBound - rest) / Double(unit.rawValue)).rounded(.up))
        let most = (limits.upperBound - rest) / unit.rawValue
        let whole = Int((position - Double(rest) / Double(unit.rawValue)).rounded())
        return min(max(whole, least), most) * unit.rawValue + rest
    }

    func stepped(_ duration: Int, by steps: Int) -> Int {
        let next = duration + steps * unit.rawValue
        return limits.contains(next) ? next : duration
    }

    func label(at index: Int) -> String {
        let seconds = index * unit.rawValue
        if seconds > 0, seconds % 3600 == 0 { return "\(seconds / 3600)h" }
        if unit == .second, seconds > 0, seconds % 60 == 0 { return "\(seconds / 60 % 60)m" }
        return "\(unit.component(of: seconds))"
    }
}
