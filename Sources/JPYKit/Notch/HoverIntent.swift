import AppKit

/// Where the pointer is and what it is doing. A check without a person can hold its own.
struct Pointer {
    var location: () -> CGPoint = { NSEvent.mouseLocation }
    var isPressed: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    /// A window dropped at the top edge leaves the pointer on the island.
    var hasJustDropped: () -> Bool = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDragged) < 0.3 }
}

/// Tells someone reaching for the island from someone passing it on the way to a menu.
struct HoverIntent {
    /// Points per second along the menu bar.
    static let passingSpeed: CGFloat = 300

    private var last: (point: CGPoint, time: TimeInterval)?
    private var since: TimeInterval?
    private var isBlocked = false

    /// Returns when the island should open if the pointer stays, or nil.
    mutating func move(to point: CGPoint, at time: TimeInterval, isInside: Bool, isDragging: Bool, delay: TimeInterval) -> TimeInterval? {
        defer { last = (point, time) }
        guard isInside else { leave(); return nil }
        if isDragging { isBlocked = true }
        guard !isBlocked else { return nil }
        if since == nil || isPassing(to: point, at: time) { since = time }
        return since.map { $0 + delay }
    }

    mutating func leave() { self = HoverIntent() }

    /// Nothing opens until the pointer has left, such as after closing with Escape.
    mutating func block() { isBlocked = true }

    private func isPassing(to point: CGPoint, at time: TimeInterval) -> Bool {
        guard let last, time > last.time else { return false }
        let across = abs(point.x - last.point.x), down = abs(point.y - last.point.y)
        return across > down * 2 && across / (time - last.time) > Self.passingSpeed
    }
}

/// Counts what keeps the panel open now. A hold somebody forgot to give back does not count next time.
struct HoldCount {
    private var forgotten = 0

    mutating func open(with holds: Int) { forgotten = holds }

    mutating func isHeld(_ holds: Int) -> Bool {
        forgotten = min(forgotten, holds)
        return holds > forgotten
    }
}
