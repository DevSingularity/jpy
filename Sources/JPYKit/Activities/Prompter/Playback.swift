import Foundation

/// Where the script is at any moment. Derived from dates, so dropped frames never change the speed.
struct Playback: Equatable {
    private(set) var position = 0.0
    private(set) var startedAt: Date?
    var length = 0.0
    /// Line heights per second.
    private(set) var rate = 0.0

    var isPlaying: Bool { startedAt != nil }

    func position(at now: Date) -> Double {
        let moved = startedAt.map { max(0, now.timeIntervalSince($0)) * rate } ?? 0
        return min(max(position + moved, 0), length)
    }

    func timeLeft(at now: Date) -> TimeInterval { rate > 0 ? (length - position(at: now)) / rate : 0 }

    mutating func play(at now: Date) {
        if startedAt == nil { startedAt = now }
    }

    mutating func pause(at now: Date) {
        position = position(at: now)
        startedAt = nil
    }

    mutating func move(to position: Double, at now: Date) {
        self.position = min(max(position, 0), length)
        if isPlaying { startedAt = now }
    }

    /// Keeps the place and changes only what comes next.
    mutating func setRate(_ rate: Double, at now: Date) {
        move(to: position(at: now), at: now)
        self.rate = rate
    }
}
