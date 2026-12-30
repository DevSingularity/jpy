import Foundation

/// Rounds finished today, and the seconds of focus on each of the last days. Numbers only, kept on this Mac.
struct FocusLog: Codable, Equatable {
    static let daysKept = 90

    private(set) var day = Date.distantPast
    private(set) var rounds = 0
    /// By the date on the wall, so a day stays where it was after a flight. Missing in logs saved before jpy kept it.
    private var days: [WallDay: Int]?

    func rounds(on date: Date, calendar: Calendar = .current) -> Int {
        calendar.isDate(day, inSameDayAs: date) ? rounds : 0
    }

    func seconds(on day: WallDay) -> Int { days?[day] ?? 0 }

    mutating func addRound(at date: Date, calendar: Calendar = .current) {
        rounds = rounds(on: date, calendar: calendar) + 1
        day = date
    }

    /// Focus past midnight counts for both days.
    mutating func add(from start: Date, to end: Date, in zone: TimeZone = .current) {
        var days = days ?? [:], start = start
        while start < end {
            let day = WallDay(start, in: zone), stop = min(end, day.adding(1).start(in: zone))
            // Never true in a real calendar, but a loop that cannot move on must end.
            guard stop > start else { break }
            days[day, default: 0] += Int(stop.timeIntervalSince(start).rounded())
            start = stop
        }
        // The newest ones, not the ones near `end`: a clock set wrong for a moment would erase them all.
        let kept = days.filter { $0.value > 0 }.sorted { $0.key > $1.key }.prefix(Self.daysKept)
        self.days = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }
}

/// Seven days of focus and the sum of the seven before.
struct FocusWeek: Equatable {
    struct Day: Equatable, Identifiable {
        var day: WallDay
        var seconds: Int
        var id: Int { day.number }
    }

    var days: [Day]
    var today: WallDay
    var lastTotal: Int

    var total: Int { days.reduce(0) { $0 + $1.seconds } }

    init(_ log: FocusLog, today: WallDay, firstWeekday: Int) {
        let first = today.adding(-((today.weekday - firstWeekday + 7) % 7))
        self.today = today
        days = (0..<7).map { offset in
            let day = first.adding(offset)
            return Day(day: day, seconds: log.seconds(on: day))
        }
        lastTotal = (1...7).reduce(0) { $0 + log.seconds(on: first.adding(-$1)) }
    }

    /// 0...1. An hour fills at least the height, so a short day does not look like a long one.
    func level(of day: Day) -> Double {
        let longest = days.map(\.seconds).max() ?? 0
        return Double(day.seconds) / Double(max(3600, longest))
    }
}
