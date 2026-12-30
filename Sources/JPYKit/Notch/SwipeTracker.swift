import AppKit

/// Turns a two-finger scroll into at most one swipe per gesture.
struct SwipeTracker {
    enum Swipe { case left, right, up, down }
    private var total = CGSize.zero
    private var fired = false
    private(set) var isHorizontal = false

    mutating func consume(_ event: NSEvent) -> Swipe? {
        guard event.hasPreciseScrollingDeltas else { isHorizontal = false; return nil }
        if event.phase == .began { total = .zero; fired = false; isHorizontal = false }
        guard event.momentumPhase == [] else { return nil }
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        return add(dx: event.scrollingDeltaX * sign, dy: event.scrollingDeltaY * sign)
    }

    /// Deltas follow the fingers: right and down are positive.
    mutating func add(dx: CGFloat, dy: CGFloat) -> Swipe? {
        total.width += dx
        total.height += dy
        isHorizontal = abs(total.width) > abs(total.height)
        guard !fired else { return nil }
        if isHorizontal, abs(total.width) > 36 { fired = true; return total.width < 0 ? .left : .right }
        if !isHorizontal, total.height > 24 { fired = true; return .down }
        // Closing by accident costs more than opening.
        if !isHorizontal, total.height < -36 { fired = true; return .up }
        return nil
    }
}
