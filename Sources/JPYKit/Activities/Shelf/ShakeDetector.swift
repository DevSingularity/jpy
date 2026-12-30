import CoreGraphics
import Foundation

/// Tells a shake from other dragging: several wide turns, back and forth, in quick succession.
struct ShakeDetector {
    /// Points back from a turn before it counts. A trembling hand stays below.
    static let width: CGFloat = 30
    static let turns = 4
    static let within: TimeInterval = 0.9

    private var across = Axis(), along = Axis()

    /// True once the path up to here is a shake.
    mutating func add(_ point: CGPoint, at time: TimeInterval) -> Bool {
        let isAcross = across.add(point.x, at: time), isAlong = along.add(point.y, at: time)
        return isAcross || isAlong
    }

    private struct Axis {
        /// The furthest point in the direction of travel.
        private var peak: (value: CGFloat, time: TimeInterval)?
        private var isRising = true
        private var turnedAt: [TimeInterval] = []

        mutating func add(_ value: CGFloat, at time: TimeInterval) -> Bool {
            guard let peak, isRising ? value <= peak.value : value >= peak.value else {
                peak = (value, time)
                return false
            }
            guard abs(value - peak.value) >= ShakeDetector.width else { return false }
            // Going down from the start is a first direction, not a turn.
            turnedAt = (turnedAt + [peak.time]).suffix(ShakeDetector.turns)
            isRising.toggle()
            self.peak = (value, time)
            return turnedAt.count == ShakeDetector.turns && time - turnedAt[0] <= ShakeDetector.within
        }
    }
}
