import Foundation

/// Watches the pointer for the whole Mac. Replaced in tests.
protocol PointerTap: Sendable {
    /// `handle` returns true to keep an event from the app. `interrupted` returns true to go on after macOS turned the tap off.
    /// Both run on the tap's own thread and must answer at once. False when macOS refuses.
    func start(handle: @escaping @Sendable (PointerEvent) -> Bool, interrupted: @escaping @Sendable () -> Bool) -> Bool
    func stop()
    func replay(_ events: [PointerEvent])
}

protocol GrabbedWindow {
    var frame: CGRect { get }
    var canResize: Bool { get }
    /// False when the window is gone.
    func move(to origin: CGPoint) -> Bool
    func resize(to size: CGSize, keeping corner: WindowCorner, of frame: CGRect) -> Bool
}

protocol WindowGrabber: Sendable {
    func window(at point: CGPoint) -> (any GrabbedWindow)?
}

/// Moves and resizes the window under the pointer. The tap only decides, windows are written on `queue`.
final class WindowDrag: @unchecked Sendable {
    struct Actions: Sendable {
        var hasAccess: @Sendable () -> Bool
        /// Fills or restores the window at a point. False when there is none.
        var toggleFill: @Sendable (CGPoint) async -> Bool
        var lostAccess: @Sendable () -> Void
    }

    private struct Session {
        let id: Int
        let window: any GrabbedWindow
        let frame: CGRect
        let start: CGPoint
        let corner: WindowCorner?
    }

    private let tap: any PointerTap
    private let windows: any WindowGrabber
    private let queue = DispatchQueue(label: "jpy.window-drag", qos: .userInteractive)

    private let lock = NSLock()
    // Behind `lock`.
    private var decider = DragDecider(modifier: .controlOption)
    private var latest: (id: Int, point: CGPoint)?
    private var isWriting = false
    private var actions: Actions?
    // On `queue`.
    private var session: Session?

    init(tap: any PointerTap = EventTap(), windows: any WindowGrabber = AccessibilityGrabber()) {
        self.tap = tap
        self.windows = windows
    }

    /// Safe to call again with another modifier.
    @MainActor
    func start(modifier: DragModifier, actions: Actions) -> Bool {
        let isRunning = lock.withLock {
            decider.modifier = modifier
            defer { self.actions = actions }
            return self.actions != nil
        }
        if isRunning { return true }
        let started = tap.start(handle: { [weak self] in self?.handle($0) ?? false }, interrupted: { [weak self] in self?.interrupted() ?? false })
        if !started { lock.withLock { self.actions = nil } }
        return started
    }

    @MainActor
    func stop() {
        guard lock.withLock({ actions != nil }) else { return }
        tap.stop()
        lock.withLock {
            actions = nil
            decider.reset()
        }
        queue.async { self.session = nil }
    }

    // MARK: On the tap's thread

    private func handle(_ event: PointerEvent) -> Bool {
        let (takes, step) = lock.withLock {
            // Stopping has begun, so everything belongs to the apps again.
            guard actions != nil else { return (false, DragDecider.Step?.none) }
            let answer = decider.handle(event)
            if case .replay(let event) = answer.step { tap.replay([event]) }
            return answer
        }
        switch step {
        case .begin(let id, .fill, let point): fill(id, at: point)
        case .begin(let id, let gesture, let point): queue.async { self.grab(id, gesture, at: point) }
        case .drag(let id, let point): post(id, point)
        case .end(let id, let point):
            if let point { post(id, point) }
            queue.async { if self.session?.id == id { self.session = nil } }
        case .replay, nil: break
        }
        return takes
    }

    private func interrupted() -> Bool {
        let actions = lock.withLock { decider.reset(); return self.actions }
        queue.async { self.session = nil }
        guard let actions else { return false }
        if actions.hasAccess() { return true }
        actions.lostAccess()
        return false
    }

    /// Only the newest position is worth writing, however many arrive meanwhile.
    private func post(_ id: Int, _ point: CGPoint) {
        let isIdle = lock.withLock {
            latest = (id, point)
            defer { isWriting = true }
            return !isWriting
        }
        if isIdle { queue.async(execute: write) }
    }

    // MARK: On the queue

    private func grab(_ id: Int, _ gesture: DragDecider.Gesture, at point: CGPoint) {
        guard let actions = lock.withLock({ actions }), actions.hasAccess(), let window = windows.window(at: point),
              gesture == .move || window.canResize else { return fail(id) }
        let frame = window.frame
        session = Session(id: id, window: window, frame: frame, start: point, corner: gesture == .resize ? .nearest(to: point, in: frame) : nil)
        lock.withLock { decider.confirm(id) }
    }

    private func write() {
        let latest = lock.withLock {
            isWriting = false
            defer { self.latest = nil }
            return self.latest
        }
        guard let latest, let session, session.id == latest.id else { return }
        let offset = CGSize(width: latest.point.x - session.start.x, height: latest.point.y - session.start.y)
        let isThere = if let corner = session.corner {
            session.window.resize(to: corner.size(of: session.frame, movedBy: offset), keeping: corner, of: session.frame)
        } else {
            session.window.move(to: CGPoint(x: (session.frame.minX + offset.width).rounded(), y: (session.frame.minY + offset.height).rounded()))
        }
        if !isThere { self.session = nil }
    }

    private func fill(_ id: Int, at point: CGPoint) {
        let actions = lock.withLock { self.actions }
        Task {
            if let actions, await actions.toggleFill(point) { lock.withLock { decider.confirm(id) } } else { fail(id) }
        }
    }

    private func fail(_ id: Int) {
        // Inside the lock, so a release handled next is replayed after its press.
        let actions = lock.withLock {
            tap.replay(decider.fail(id))
            return self.actions
        }
        if let actions, !actions.hasAccess() { actions.lostAccess() }
    }

    /// Waits for the writes asked for so far.
    func settle() { queue.sync {} }
}
