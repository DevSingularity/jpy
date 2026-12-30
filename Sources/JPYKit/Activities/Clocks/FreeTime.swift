import Foundation

/// Stretches of free time, sorted and never touching.
struct FreeTime: Equatable {
    private(set) var blocks: [DateInterval] = []

    mutating func add(_ block: DateInterval) {
        guard block.duration > 0 else { return }
        let touching = blocks.filter { $0.intersects(block) }
        let merged = touching.reduce(block) { DateInterval(start: min($0.start, $1.start), end: max($0.end, $1.end)) }
        blocks = (blocks.filter { !touching.contains($0) } + [merged]).sorted()
    }

    mutating func remove(_ block: DateInterval) { blocks.removeAll { $0 == block } }
    mutating func clear() { blocks = [] }
    mutating func dropPast(now: Date) { if blocks.contains(where: { $0.end <= now }) { blocks.removeAll { $0.end <= now } } }

    func block(at date: Date) -> DateInterval? { blocks.first { $0.start <= date && date < $0.end } }
    func blocks(in window: DateInterval) -> [DateInterval] { blocks.filter { $0.end > window.start && $0.start < window.end } }
}

/// What leaves the Mac. It uses cities, never the private names people give their clocks.
struct ClockShare: Equatable {
    var home: ClockPlace
    var them: ClockPlace
    var moment: Date
    var blocks: [DateInterval]
    var format: ClockFormat

    var isSameTime: Bool { home.city == them.city && home.zone == them.zone }

    var text: String {
        guard !blocks.isEmpty else { return line(DateInterval(start: moment, duration: 0)) }
        return (["I'm free:"] + blocks.map(line)).joined(separator: "\n")
    }

    private func line(_ block: DateInterval) -> String {
        let places = isSameTime ? [home] : [home, them]
        return format.day(block.start, in: home.timeZone) + ": " + places.map { "\(times(block, at: $0)) in \($0.city)" }.joined(separator: ", ")
    }

    /// Adds the date when it is not the one the line starts with.
    func times(_ block: DateInterval, at place: ClockPlace) -> String {
        let zone = place.timeZone
        let text = block.duration == 0 ? format.time(block.start, in: zone) : format.range(block, in: zone)
        let isOtherDay = ClockMath.dayOffset(from: home.timeZone, to: zone, at: block.start) != 0
        return isOtherDay ? "\(text) (\(format.day(block.start, in: zone)))" : text
    }

    /// Your days that hold a block, for the picture.
    var days: [(window: DateInterval, blocks: [DateInterval])] {
        let starts = Set(blocks.map { ClockMath.day(of: $0.start, in: home.timeZone) })
        return starts.sorted().map { day in (day, blocks.filter { day.contains($0.start) && $0.start < day.end }) }
    }
}
