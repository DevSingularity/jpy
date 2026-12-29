import CoreGraphics
import Foundation

struct PointerEvent: Equatable, Sendable {
    enum Phase: Sendable { case down, dragged, up }
    enum Button: Sendable { case left, right }

    /// What macOS sent, so an event handed back keeps its movement and pressure. Never changed once stored.
    struct Original: Equatable, @unchecked Sendable {
        let event: CGEvent
        static func == (one: Original, other: Original) -> Bool { one.event === other.event }
    }

    var phase: Phase
    var button: Button
    /// From the top left of the main display, like Accessibility.
    var point: CGPoint
    var flags: CGEventFlags = []
    var clicks = 1
    /// Sent by jpy to hand a click back.
    var isReplay = false
    var original: Original?

    static let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
}

/// Decides which clicks belong to jpy. No I/O, so it answers at once.
///
/// A press is taken before anyone knows whether a window is under it. It stays held until the pointer moves a window.
/// Everything else is handed back to the app in the order it happened: when in doubt, the click goes through.
struct DragDecider {
    enum Gesture: Equatable, Sendable { case move, resize, fill }
    enum Step: Equatable {
        case begin(id: Int, Gesture, CGPoint)
        case drag(id: Int, CGPoint)
        case end(id: Int, CGPoint)
        case giveBack(id: Int, [PointerEvent])
    }

    private struct Active {
        var id: Int
        var start: PointerEvent
        var gesture: Gesture
        var hasMoved = false
        var isHandedBack = false
    }

    private struct Held {
        var events: [PointerEvent]
        var time: TimeInterval
        var isConfirmed = false
    }

    /// Less than this is a shaky click.
    static let slack: CGFloat = 3
    /// A click older than this could land on something that was not there when it was made.
    static let tooLate: TimeInterval = 0.5
    private static let heldLimit = 32

    var modifier: DragModifier
    private var active: Active?
    private var held: [Int: Held] = [:]
    private var echoes = Echoes()
    private var lastID = 0

    init(modifier: DragModifier) { self.modifier = modifier }

    /// `takes` is true when the app must not see the event.
    mutating func handle(_ event: PointerEvent, at now: TimeInterval = 0) -> (takes: Bool, step: Step?) {
        // Matched first, so a recognised event does not leave its echo behind.
        let isEcho = echoes.take(event, at: now)
        if isEcho || event.isReplay { return (false, nil) }
        if event.phase == .down { return press(event, at: now) }
        guard var current = active, current.start.button == event.button else { return (false, nil) }
        if event.phase == .up { active = nil }
        // Through the same door as the press, or the app could see the release first.
        if current.isHandedBack { return (true, .giveBack(id: current.id, handBack([event], at: now))) }

        current.hasMoved = current.hasMoved || hypot(event.point.x - current.start.point.x, event.point.y - current.start.point.y) > Self.slack
        hold(event, for: current)
        if event.phase == .up {
            // Nothing was dragged, so it was a click for the app, whatever is under it.
            if !current.hasMoved, current.gesture != .fill { return (true, .giveBack(id: current.id, release(current.id, at: now))) }
            return (true, .end(id: current.id, event.point))
        }
        active = current
        return (true, current.hasMoved ? .drag(id: current.id, event.point) : nil)
    }

    private mutating func press(_ event: PointerEvent, at now: TimeInterval) -> (takes: Bool, step: Step?) {
        // A second press of the same button means the release got lost.
        if active?.start.button == event.button { active = nil }
        guard active == nil, event.flags.intersection(PointerEvent.modifiers) == modifier.flags else { return (false, nil) }
        lastID += 1
        let gesture: Gesture = event.button == .right ? .resize : event.clicks > 0 && event.clicks.isMultiple(of: 2) ? .fill : .move
        active = Active(id: lastID, start: event, gesture: gesture)
        held[lastID] = Held(events: [event], time: now)
        return (true, .begin(id: lastID, gesture, event.point))
    }

    private mutating func hold(_ event: PointerEvent, for current: Active) {
        guard var item = held[current.id] else { return }
        // jpy has the window and it moves, so the app gets none of this.
        if item.isConfirmed, current.hasMoved, current.gesture != .fill { return held[current.id] = nil }
        // The press and the newest position matter most.
        if item.events.count >= Self.heldLimit { item.events.removeLast() }
        item.events.append(event)
        held[current.id] = item
    }

    /// jpy has the window. False when the click already went back, and then the window must stay.
    mutating func confirm(_ id: Int) -> Bool {
        guard held[id] != nil else { return false }
        held[id]?.isConfirmed = true
        // Released already. A click without movement would be gone from `held` by now.
        if active?.id != id || active?.hasMoved == true, !isFill(id) { held[id] = nil }
        return true
    }

    private func isFill(_ id: Int) -> Bool {
        held[id]?.events.first.map { $0.button == .left && $0.clicks > 0 && $0.clicks.isMultiple(of: 2) } ?? false
    }

    /// The window was filled.
    mutating func finish(_ id: Int) { held[id] = nil }

    /// Nothing to move there. Returns what the app should receive.
    mutating func fail(_ id: Int, at now: TimeInterval = 0) -> [PointerEvent] {
        if active?.id == id { active?.isHandedBack = true }
        guard let time = held[id]?.time, now - time <= Self.tooLate else {
            held[id] = nil
            return []
        }
        return release(id, at: now)
    }

    /// No answer in time. A window that was found keeps its press.
    mutating func expire(_ id: Int, at now: TimeInterval) -> [PointerEvent] {
        held[id]?.isConfirmed == false ? fail(id, at: now) : []
    }

    /// The tap is off. Returns clicks nobody has answered yet, whole, so no app is left with a button down.
    mutating func reset(at now: TimeInterval = 0) -> [PointerEvent] {
        let moving = active.flatMap { $0.hasMoved ? $0.id : nil }
        let clicks = held.sorted { $0.key < $1.key }.filter { $0.key != moving && now - $0.value.time <= Self.tooLate && !($0.value.isConfirmed && isFill($0.key)) }
        active = nil
        held = [:]
        return clicks.flatMap { _, item in
            guard var up = item.events.first, item.events.last?.phase != .up else { return item.events }
            (up.phase, up.original) = (.up, nil)
            return item.events + [up]
        }
    }

    private mutating func release(_ id: Int, at now: TimeInterval) -> [PointerEvent] {
        handBack(held.removeValue(forKey: id)?.events ?? [], at: now)
    }

    private mutating func handBack(_ events: [PointerEvent], at now: TimeInterval) -> [PointerEvent] {
        echoes.expect(events, at: now)
        return events
    }
}

/// Knows events jpy sent by what they are, should their marks get lost on the way. Each is let through once.
private struct Echoes {
    private static let life: TimeInterval = 2
    private static let limit = 64

    private var expected: [(event: PointerEvent, until: TimeInterval)] = []

    mutating func expect(_ events: [PointerEvent], at now: TimeInterval) {
        expected = (expected + events.map { ($0, now + Self.life) }).suffix(Self.limit)
    }

    mutating func take(_ event: PointerEvent, at now: TimeInterval) -> Bool {
        expected.removeAll { $0.until < now }
        guard let index = expected.firstIndex(where: { old, _ in
            old.phase == event.phase && old.button == event.button && abs(old.point.x - event.point.x) <= 1 && abs(old.point.y - event.point.y) <= 1
        }) else { return false }
        expected.remove(at: index)
        return true
    }
}

/// Trips when something happens more than `limit` times within `period`.
struct TripWire {
    let limit: Int
    let period: TimeInterval
    private var times: [TimeInterval] = []

    init(limit: Int, period: TimeInterval) {
        self.limit = limit
        self.period = period
    }

    mutating func trips(at now: TimeInterval) -> Bool {
        times = times.filter { now - $0 < period } + [now]
        guard times.count > limit else { return false }
        // Turning the option on again is a fresh start.
        times = []
        return true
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
