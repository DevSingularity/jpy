import Foundation

/// Tells a clock someone set by hand from time that passed. Deleting by age waits until the clock is back, because a wrong date makes everything look old.
struct ClockCheck {
    var date = Date.now
    var start = ContinuousClock.now

    /// Days are what ages are counted in, so less than one does no harm.
    func isPlausible(_ now: Date) -> Bool {
        let passed = (ContinuousClock.now - start) / .seconds(1)
        return abs(now.timeIntervalSince(date) - passed) < 86_400
    }
}
