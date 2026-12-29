import Foundation

/// A daylight saving change that alters how far apart two places are.
struct ClockShift: Equatable {
    static let horizon: TimeInterval = 21 * 86_400

    let date: Date
    let isYours: Bool
    /// How far the clock moves, in seconds. Negative goes back.
    let change: Int
    /// From you to them afterwards.
    let gap: Int

    static func upcoming(from local: TimeZone, to remote: TimeZone, after now: Date) -> ClockShift? {
        let changes = [(remote, false), (local, true)].compactMap { zone, isYours -> ClockShift? in
            guard let date = zone.nextDaylightSavingTimeTransition(after: now), date.timeIntervalSince(now) <= horizon else { return nil }
            // A day either side, because places that change together may do so hours apart.
            let before = date.addingTimeInterval(-86_400), after = date.addingTimeInterval(86_400)
            let gap = ClockMath.gap(from: local, to: remote, at: after)
            guard gap != ClockMath.gap(from: local, to: remote, at: before) else { return nil }
            return ClockShift(date: date, isYours: isYours, change: zone.secondsFromGMT(for: after) - zone.secondsFromGMT(for: before), gap: gap)
        }
        return changes.min { $0.date < $1.date }
    }

    func sentence(them: ClockPlace, home: TimeZone, format: ClockFormat) -> String {
        let zone = isYours ? home : them.timeZone
        // The date on the wall right before the change, which is the one that gets announced.
        let lastMoment = date.addingTimeInterval(-1)
        let wall = TimeZone(secondsFromGMT: zone.secondsFromGMT(for: lastMoment)) ?? zone
        let amount = abs(change) == 3600 ? "1 hour" : ClockMath.duration(seconds: change)
        let mover = isYours ? "Your clock" : them.displayName
        let direction = change < 0 ? "back" : "forward"
        let distance = gap == 0 ? "at the same time as you" : "\(ClockMath.duration(seconds: gap)) \(gap < 0 ? "behind" : "ahead")"
        // A long name would push the part that matters off the line.
        let subject = !isYours ? "it is" : them.displayName.count > 20 ? "they are" : "\(them.displayName) is"
        return "\(mover) goes \(direction) \(amount) on \(format.day(date, in: wall)). Then \(subject) \(distance)."
    }
}
