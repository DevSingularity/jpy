import CoreGraphics

struct PointerEvent: Equatable, Sendable {
    enum Phase: Sendable { case down, dragged, up }
    enum Button: Sendable { case left, right }

    var phase: Phase
    var button: Button
    /// From the top left of the main display, like Accessibility.
    var point: CGPoint
    var flags: CGEventFlags = []
    var clicks = 1
    /// Sent by jpy to hand a click back.
    var isReplay = false

    static let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
}

/// Decides which clicks belong to jpy. No I/O, so it answers at once.
///
/// A click is taken before anyone knows whether a window is under it. It stays pending until `confirm` or `fail`,
/// and a failed one is handed back to the app in the order it happened.
struct DragDecider {
    enum Gesture: Equatable, Sendable { case move, resize, fill }
    enum Step: Equatable {
        case begin(id: Int, Gesture, CGPoint)
        case drag(id: Int, CGPoint)
        /// `point` is nil when the pointer never really moved.
        case end(id: Int, CGPoint?)
        case replay(PointerEvent)
    }

    private struct Active {
        var id: Int
        var start: PointerEvent
        var hasMoved = false
        var isHandedBack = false
    }

    /// Less than this is a shaky click.
    static let slack: CGFloat = 3

    var modifier: DragModifier
    private var active: Active?
    private var pending: [Int: [PointerEvent]] = [:]
    private var lastID = 0

    init(modifier: DragModifier) { self.modifier = modifier }

    /// `takes` is true when the app must not see the event.
    mutating func handle(_ event: PointerEvent) -> (takes: Bool, step: Step?) {
        if event.isReplay { return (false, nil) }
        if event.phase == .down { return press(event) }
        guard var current = active, current.start.button == event.button else { return (false, nil) }
        if event.phase == .up { active = nil }
        // Through the same door as the press, or the app could see the release first.
        if current.isHandedBack { return (true, .replay(event)) }

        current.hasMoved = current.hasMoved || hypot(event.point.x - current.start.point.x, event.point.y - current.start.point.y) > Self.slack
        if event.phase == .up {
            pending[current.id]?.append(event)
            return (true, .end(id: current.id, current.hasMoved ? event.point : nil))
        }
        active = current
        return (true, current.hasMoved ? .drag(id: current.id, event.point) : nil)
    }

    private mutating func press(_ event: PointerEvent) -> (takes: Bool, step: Step?) {
        // A second press of the same button means the release got lost.
        if active?.start.button == event.button { active = nil }
        guard active == nil, event.flags.intersection(PointerEvent.modifiers) == modifier.flags else { return (false, nil) }
        lastID += 1
        active = Active(id: lastID, start: event)
        pending[lastID] = [event]
        let gesture: Gesture = event.button == .right ? .resize : event.clicks.isMultiple(of: 2) ? .fill : .move
        return (true, .begin(id: lastID, gesture, event.point))
    }

    /// jpy has the window.
    mutating func confirm(_ id: Int) { pending[id] = nil }

    /// Nothing to move there. Returns what the app should have received.
    mutating func fail(_ id: Int) -> [PointerEvent] {
        if active?.id == id { active?.isHandedBack = true }
        return pending.removeValue(forKey: id) ?? []
    }

    /// Events were missed. A press without its release would leave the app thinking the button is down.
    mutating func reset() {
        active = nil
        pending = pending.filter { $0.value.last?.phase == .up }
    }
}

enum WindowCorner: CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight

    static let minimum = CGSize(width: 120, height: 80)

    static func nearest(to point: CGPoint, in frame: CGRect) -> WindowCorner {
        switch (point.x < frame.midX, point.y < frame.midY) {
        case (true, true): .topLeft
        case (false, true): .topRight
        case (true, false): .bottomLeft
        case (false, false): .bottomRight
        }
    }

    private var movesLeft: Bool { self == .topLeft || self == .bottomLeft }
    private var movesTop: Bool { self == .topLeft || self == .topRight }

    func size(of frame: CGRect, movedBy offset: CGSize) -> CGSize {
        // A window that is already smaller must not jump.
        let least = CGSize(width: min(Self.minimum.width, frame.width), height: min(Self.minimum.height, frame.height))
        return CGSize(width: max(least.width, frame.width + (movesLeft ? -offset.width : offset.width)).rounded(),
               height: max(least.height, frame.height + (movesTop ? -offset.height : offset.height)).rounded())
    }

    /// Keeps the opposite corner still, whatever size the app agreed to.
    func origin(for size: CGSize, resizing frame: CGRect) -> CGPoint {
        CGPoint(x: movesLeft ? frame.maxX - size.width : frame.minX, y: movesTop ? frame.maxY - size.height : frame.minY)
    }
}
