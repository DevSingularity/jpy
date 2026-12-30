import Foundation

/// How fast a device runs down while it is in use, to say how long it lasts.
struct BatteryUse: Codable, Equatable {
    private(set) var level: Int
    private var seen: Date
    /// Set at the first drop, because until then nobody knows how long the level has been the same.
    private var start: Int?
    /// Seconds of use since `start`, and until the last drop.
    private var used: TimeInterval = 0
    private var usedAtDrop: TimeInterval = 0

    /// Longer without a look means the Mac slept or the device was away, which is not use.
    static let longestGap: TimeInterval = 20 * 60
    static let leastDrop = 5
    static let leastUse: TimeInterval = 30 * 60

    init(level: Int, at date: Date) { (self.level, seen) = (level, date) }

    mutating func see(_ new: Int, at date: Date) {
        let gap = date.timeIntervalSince(seen)
        guard new <= level, gap >= 0 else { return self = Self(level: new, at: date) }
        if start != nil, gap <= Self.longestGap { used += gap }
        if new < level {
            if start == nil { start = new }
            usedAtDrop = used
        }
        (level, seen) = (new, date)
    }

    /// Seconds of use left. nil until enough of it was seen.
    var left: TimeInterval? {
        guard let start, start - level >= Self.leastDrop, usedAtDrop >= Self.leastUse else { return nil }
        let each = usedAtDrop / Double(start - level)
        return max(0, each * Double(level) - (used - usedAtDrop))
    }

    /// Short enough to stand beside the camera.
    var brief: String? {
        guard let hours = left.map({ $0 / 3600 }), hours < 100 else { return nil }
        return hours < 1 ? "Under 1h left" : "About \(Int(hours.rounded()))h left"
    }

    /// Rough on purpose: many devices report only every tenth percent.
    var text: String? {
        guard let hours = left.map({ $0 / 3600 }), hours < 100 else { return nil }
        if hours < 1 { return "Under 1h of use left" }
        return "About \(Int(hours.rounded()))h of use left"
    }
}
