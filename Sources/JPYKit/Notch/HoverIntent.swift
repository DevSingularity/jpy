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

/// Acts once the pointer has rested on the island. A resting pointer sends nothing, so the wait runs on its own.
@MainActor
final class HoverDelay {
    private var intent = HoverIntent()
    private var deadline: TimeInterval?
    private var task: Task<Void, Never>?

    func move(to point: CGPoint, isInside: Bool, isDragging: Bool, delay: TimeInterval, act: @escaping @MainActor () -> Void) {
        let now = ProcessInfo.processInfo.systemUptime
        let next = intent.move(to: point, at: now, isInside: isInside, isDragging: isDragging, delay: delay)
        guard next != deadline else { return }
        task?.cancel()
        deadline = next
        guard let next else { return }
        task = Task {
            try? await Task.sleep(for: .seconds(max(0, next - now)))
            if !Task.isCancelled { act() }
        }
    }

    func block() { intent.block() }

    func end() {
        task?.cancel()
        (task, deadline, intent) = (nil, nil, HoverIntent())
    }
}

/// The panel closes on the second look outside, so cutting a corner on the way to a button does not close it.
struct Leaving {
    private var hasEntered: Bool
    private var looks = 0

    init(hasEntered: Bool = false) { self.hasEntered = hasEntered }

    /// Returns true when the pointer has really left. Where the panel must stay, leaving starts again.
    mutating func look(isInside: Bool, mayClose: Bool) -> Bool {
        if isInside { hasEntered = true }
        looks = hasEntered && !isInside && mayClose ? looks + 1 : 0
        return looks > 1
    }
}

/// Follows clicks in other apps and the pointer, only while the panel is open.
@MainActor
final class OutsideWatch {
    private var clicks: Any?
    private var timer: Timer?

    var isRunning: Bool { clicks != nil || timer != nil }

    func start(onClick: @escaping @MainActor () -> Void, onTick: @escaping @MainActor () -> Void) {
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in MainActor.assumeIsolated(onClick) }
        let timer = Timer(timeInterval: 0.2, repeats: true) { _ in MainActor.assumeIsolated(onTick) }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        clicks.map(NSEvent.removeMonitor)
        timer?.invalidate()
        (clicks, timer) = (nil, nil)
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
