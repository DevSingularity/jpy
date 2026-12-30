import Foundation

enum DayPart: Equatable { case work, awake, night }

struct DaySpan: Equatable {
    var part: DayPart
    var interval: DateInterval
}

/// Your day and theirs over the same stretch of time.
struct DayPlan: Equatable {
    enum Match: Equatable { case bothWork, theirWork, yourWork, bothAwake, nothing }

    let window: DateInterval
    let yours: [DaySpan]
    let theirs: [DaySpan]
    let match: Match
    let overlap: [DateInterval]

    init(window: DateInterval, home: ClockPlace, them: ClockPlace) {
        self.window = window
        yours = Self.spans(over: window, in: home.timeZone, hours: home.workingHours)
        theirs = Self.spans(over: window, in: them.timeZone, hours: them.workingHours)
        let yourWork = Self.intervals(yours) { $0 == .work }, theirWork = Self.intervals(theirs) { $0 == .work }
        let youAwake = Self.intervals(yours) { $0 != .night }, theyAwake = Self.intervals(theirs) { $0 != .night }
        let candidates: [(Match, [DateInterval])] = [
            (.bothWork, Self.common(yourWork, theirWork)),
            (.theirWork, Self.common(youAwake, theirWork)),
            (.yourWork, Self.common(yourWork, theyAwake)),
            (.bothAwake, Self.common(youAwake, theyAwake)),
        ]
        // A few shared minutes at the edge of two workdays say less than a whole evening.
        let best = candidates.first { $0.1.reduce(0) { $0 + $1.duration } >= 3600 } ?? candidates.first { !$0.1.isEmpty }
        match = best?.0 ?? .nothing
        overlap = best?.1 ?? []
    }

    /// Walks the day in quarter hours, which every current zone and daylight saving change lines up with.
    static func spans(over window: DateInterval, in zone: TimeZone, hours: WorkingHours) -> [DaySpan] {
        var spans: [DaySpan] = []
        var start = window.start
        while start < window.end {
            let end = min(start.addingTimeInterval(ClockMath.stepSeconds), window.end)
            let part = part(minute: ClockMath.minuteOfDay(start, in: zone), hours: hours)
            if spans.last?.part == part {
                spans[spans.count - 1].interval.end = end
            } else {
                spans.append(DaySpan(part: part, interval: DateInterval(start: start, end: end)))
            }
            start = end
        }
        return spans
    }

    static func part(minute: Int, hours: WorkingHours) -> DayPart {
        if hours.contains(minute: minute) { return .work }
        return minute >= 23 * 60 || minute < 7 * 60 ? .night : .awake
    }

    /// Where a new day starts for them inside your day.
    static func midnights(in window: DateInterval, zone: TimeZone) -> [Date] {
        let next = ClockMath.day(of: window.start, in: zone).end
        return next > window.start && next < window.end ? [next] : []
    }

    private static func intervals(_ spans: [DaySpan], where matches: (DayPart) -> Bool) -> [DateInterval] {
        spans.filter { matches($0.part) }.reduce(into: []) { result, span in
            if result.last?.end == span.interval.start { result[result.count - 1].end = span.interval.end } else { result.append(span.interval) }
        }
    }

    private static func common(_ a: [DateInterval], _ b: [DateInterval]) -> [DateInterval] {
        a.flatMap { one in b.compactMap { one.intersection(with: $0) } }.filter { $0.duration > 0 }.sorted()
    }

    func sentence(home: TimeZone, format: ClockFormat) -> String {
        let hours = format.ranges(overlap, in: home)
        return switch match {
        case .bothWork: "You both work \(hours) your time"
        case .theirWork: "Their workday overlaps your \(hours)"
        case .yourWork: "They are awake during your \(hours)"
        case .bothAwake: "Both awake \(hours) your time"
        case .nothing: "One of you is always asleep on this day"
        }
    }
}
