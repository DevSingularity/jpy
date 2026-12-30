import Foundation

/// How much of the day, week, month or year is gone.
struct TimePassed: Equatable, Identifiable {
    enum Unit: String, CaseIterable { case day, week, month, year }

    let unit: Unit
    let fraction: Double
    let left: String

    var id: Unit { unit }
    var title: String { unit.rawValue.capitalized }
    /// Rounded down, so nothing is full before it is over.
    var percent: String { "\(Int(fraction * 100))%" }

    init(_ unit: Unit, at now: Date, calendar: Calendar) {
        self.unit = unit
        let component: Calendar.Component = switch unit {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
        let interval = calendar.dateInterval(of: component, for: now) ?? DateInterval(start: now, duration: 1)
        fraction = min(max(now.timeIntervalSince(interval.start) / interval.duration, 0), 1)
        if unit == .day {
            let hours = Int(interval.end.timeIntervalSince(now) / 3600)
            left = hours == 0 ? "Under an hour left" : hours == 1 ? "1 hour left" : "\(hours) hours left"
        } else {
            let zone = calendar.timeZone
            let days = WallDay(interval.end, in: zone).number - WallDay(now, in: zone).number - 1
            left = days == 0 ? "Last day" : days == 1 ? "1 day left" : "\(days) days left"
        }
    }
}
