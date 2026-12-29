import Foundation

/// Keeps dates, never tick counts, so sleep and lag cannot cause drift.
struct Countdown: Codable, Equatable {
    enum Phase: Codable, Equatable {
        case idle
        case running(end: Date)
        case paused(remaining: TimeInterval)
        case finished(at: Date)
    }

    static let longest = 23 * 3600 + 59 * 60 + 59

    var duration = 300
    var phase = Phase.idle

    var isRunning: Bool {
        if case .running = phase { true } else { false }
    }

    func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .idle: TimeInterval(duration)
        case .running(let end): max(0, end.timeIntervalSince(now))
        case .paused(let remaining): remaining
        case .finished: 0
        }
    }

    /// Whole seconds as shown, rounded up so zero appears only at the end.
    func secondsLeft(at now: Date) -> Int { Int(remaining(at: now).rounded(.up)) }

    func fractionLeft(at now: Date) -> Double {
        duration > 0 ? min(1, remaining(at: now) / Double(duration)) : 0
    }

    mutating func start(at now: Date) {
        guard duration > 0 else { return }
        phase = .running(end: now.addingTimeInterval(TimeInterval(duration)))
    }

    mutating func pause(at now: Date) {
        guard isRunning else { return }
        phase = .paused(remaining: remaining(at: now))
    }

    mutating func resume(at now: Date) {
        guard case .paused(let remaining) = phase else { return }
        phase = .running(end: now.addingTimeInterval(remaining))
    }

    /// Returns true when this call moved a running timer to its finished state.
    mutating func finishIfDue(at now: Date) -> Bool {
        guard case .running(let end) = phase, end <= now else { return false }
        phase = .finished(at: end)
        return true
    }
}

struct Stopwatch: Equatable {
    private(set) var startedAt: Date?
    private(set) var banked: TimeInterval = 0

    var isRunning: Bool { startedAt != nil }

    func elapsed(at now: Date) -> TimeInterval {
        banked + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    mutating func start(at now: Date) {
        if startedAt == nil { startedAt = now }
    }

    mutating func pause(at now: Date) {
        banked = elapsed(at: now)
        startedAt = nil
    }
}

enum TimerFormat {
    /// "4:05" or "1:04:59".
    static func clock(_ seconds: Int) -> String {
        let (hours, minutes, rest) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    static func tenth(_ elapsed: TimeInterval) -> String { ".\(Int(elapsed * 10) % 10)" }

    static func spoken(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
