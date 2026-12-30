import Foundation

/// Where the script is at any moment. Derived from dates, so dropped frames never change the speed.
struct Playback: Equatable {
    private(set) var position = 0.0
    private(set) var startedAt: Date?
    var length = 0.0
    /// Line heights per second.
    private(set) var rate = 0.0
    private var glide: Glide?

    /// A soft move to a new place, used when the voice sets the pace.
    private struct Glide: Equatable {
        static let seconds = 0.45
        var from: Double
        var start: Date

        func position(to end: Double, at now: Date) -> Double {
            let t = min(max(now.timeIntervalSince(start) / Self.seconds, 0), 1)
            return from + (end - from) * t * t * (3 - 2 * t)
        }
    }

    var isPlaying: Bool { startedAt != nil }

    func position(at now: Date) -> Double {
        if let glide { return min(max(glide.position(to: position, at: now), 0), length) }
        let moved = startedAt.map { max(0, now.timeIntervalSince($0)) * rate } ?? 0
        return min(max(position + moved, 0), length)
    }

    func timeLeft(at now: Date) -> TimeInterval { rate > 0 ? (length - position(at: now)) / rate : 0 }

    mutating func play(at now: Date) {
        if startedAt == nil { startedAt = now }
    }

    mutating func pause(at now: Date) {
        // A glide ends where it was going, so the line being read is not cut off.
        position = glide == nil ? position(at: now) : position
        glide = nil
        startedAt = nil
    }

    mutating func move(to position: Double, at now: Date) {
        glide = nil
        self.position = min(max(position, 0), length)
        if isPlaying { startedAt = now }
    }

    mutating func glide(to position: Double, at now: Date) {
        let from = self.position(at: now), target = min(max(position, 0), length)
        guard target != self.position else { return }
        self.position = target
        glide = Glide(from: from, start: now)
    }

    /// Keeps the place and changes only what comes next.
    mutating func setRate(_ rate: Double, at now: Date) {
        move(to: position(at: now), at: now)
        self.rate = rate
    }
}
