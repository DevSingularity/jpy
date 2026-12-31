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
    /// Set while this run is a focus round or its break.
    var session: FocusSession?
    /// Focus from here on is not in the log yet. nil while the Mac sleeps, since nobody is there.
    var uncounted: Date?
    /// Set while the Mac sleeps in the middle of this run.
    var asleepSince: Date?
    /// Such a round is not one of the day's rounds. nil in what an older jpy saved.
    var wasSleptThrough: Bool?
    /// What this focus round is on. Only while it runs.
    var name: String?
    /// With the time that was added, without pauses. nil in what an older jpy saved.
    var length: TimeInterval?
    /// Finished rounds the calendar has not answered for. Saved with the end itself, so a crash neither loses nor doubles one.
    var unwritten: [FinishedRound]?

    /// Shorter is a lid closed on the way to another desk.
    static let shortSleep: TimeInterval = 120

    /// Seconds this run lasts.
    var total: Int { session?.seconds ?? duration }

    /// Running or paused.
    var isUnderway: Bool {
        switch phase {
        case .running, .paused: true
        default: false
        }
    }

    var isRunning: Bool {
        if case .running = phase { true } else { false }
    }

    func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .idle: TimeInterval(total)
        case .running(let end): max(0, end.timeIntervalSince(now))
        case .paused(let remaining): remaining
        case .finished: 0
        }
    }

    /// Whole seconds as shown, rounded up so zero appears only at the end.
    func secondsLeft(at now: Date) -> Int { Int(remaining(at: now).rounded(.up)) }

    func fractionLeft(at now: Date) -> Double {
        total > 0 ? min(1, remaining(at: now) / Double(total)) : 0
    }

    mutating func start(at now: Date) {
        guard total > 0 else { return }
        phase = .running(end: now.addingTimeInterval(TimeInterval(total)))
        (uncounted, asleepSince, wasSleptThrough, length) = (now, nil, nil, TimeInterval(total))
    }

    mutating func sleep(at now: Date) {
        guard isRunning else { return }
        (uncounted, asleepSince) = (nil, now)
    }

    /// A short sleep changes nothing. A long one is no focus, and only what the run lost to it counts, not the night after its end.
    mutating func wake(at now: Date) {
        guard case .running(let end) = phase else { return asleepSince = nil }
        if let slept = asleepSince, min(now, end).timeIntervalSince(slept) <= Self.shortSleep {
            uncounted = slept
        } else {
            if asleepSince != nil { wasSleptThrough = true }
            uncounted = uncounted ?? now
        }
        asleepSince = nil
    }

    mutating func pause(at now: Date) {
        guard isRunning else { return }
        phase = .paused(remaining: remaining(at: now))
        uncounted = nil
    }

    mutating func resume(at now: Date) {
        guard case .paused(let remaining) = phase else { return }
        phase = .running(end: now.addingTimeInterval(remaining))
        uncounted = now
    }

    /// Longer than planned, also right after the end. Its own length stays, for the next time.
    mutating func extend(by seconds: TimeInterval, at now: Date) {
        guard phase != .idle else { return }
        let left = min(remaining(at: now) + seconds, TimeInterval(Self.longest))
        length = (length ?? TimeInterval(total)) + left - remaining(at: now)
        switch phase {
        case .idle: break
        case .paused: phase = .paused(remaining: left)
        case .running: phase = .running(end: now.addingTimeInterval(left))
        case .finished: (phase, uncounted) = (.running(end: now.addingTimeInterval(left)), now)
        }
    }

    /// The stretch of focus since the last count, which then starts again from `now`.
    mutating func takeFocus(at now: Date) -> (start: Date, end: Date)? {
        guard case .running(let end) = phase, session?.isFocus == true, let start = uncounted else { return nil }
        uncounted = now
        let stop = min(now, end)
        return stop > start ? (start, stop) : nil
    }

    /// Returns true when this call moved a running timer to its finished state.
    mutating func finishIfDue(at now: Date) -> Bool {
        guard case .running(let end) = phase, end <= now else { return false }
        phase = .finished(at: end)
        uncounted = nil
        return true
    }

    /// Whether what just ended is one of the day's rounds.
    var isRound: Bool {
        guard case .finished = phase else { return false }
        return session?.isFocus == true && wasSleptThrough != true
    }

    /// As long as the focus was, so a pause over lunch does not fill the calendar. In whole seconds, as calendars keep them.
    var finishedRound: FinishedRound? {
        guard isRound, case .finished(let date) = phase else { return nil }
        let end = Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded(.down))
        return FinishedRound(name: name, start: end - (length ?? TimeInterval(total)).rounded(), end: end)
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

enum DisplayTick {
    /// Seconds until a value of `seconds` shows its next whole second. Never close to zero,
    /// so a value stuck at a boundary cannot make the display spin.
    static func wait(_ seconds: TimeInterval) -> TimeInterval {
        let rest = seconds - seconds.rounded(.down)
        // A hair past the boundary, so rounding lands on the new second.
        return (rest < 0.02 ? rest + 1 : rest) + 0.005
    }
}

enum TimerFormat {
    /// "4:05" or "1:04:59".
    static func clock(_ seconds: Int) -> String {
        let (hours, minutes, rest) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    /// "45m" or "2h 30m".
    static func total(_ seconds: Int) -> String {
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        if hours == 0 { return "\(minutes)m" }
        return minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
    }

    static func tenth(_ elapsed: TimeInterval) -> String { ".\(Int(elapsed * 10) % 10)" }

    static func spoken(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
