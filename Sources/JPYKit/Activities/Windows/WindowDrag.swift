import CoreGraphics
import Foundation

/// Watches the pointer for the whole Mac. Replaced in tests.
protocol PointerTap: Sendable {
    /// `handle` returns true to keep an event from the app. `interrupted` says that macOS turned the tap off, and it stays off.
    /// Both run on the tap's own thread and must answer at once. False when macOS refuses.
    func start(handle: @escaping @Sendable (PointerEvent) -> Bool, interrupted: @escaping @Sendable () -> Void) -> Bool
    func stop()
    /// Every event goes straight to the apps until `resume`. Both can be called from any thread, also after `stop`.
    func suspend()
    func resume()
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
///
/// A tap that goes wrong can hold up every click on the Mac, so any doubt turns it off first and asks later.
final class WindowDrag: @unchecked Sendable {
    /// Why dragging gave up until someone turns it on again.
    enum StopReason: Sendable { case escape, trouble }

    struct Actions: Sendable {
        /// Quick, but can be a moment out of date.
        var hasAccess: @Sendable () -> Bool
        /// Asks another app, so the answer is current. Can wait, so never on the tap's thread.
        var confirmsAccess: @Sendable () -> Bool
        /// Fills or restores the window at a point. Must ask `claim` right before moving it, and leave it alone on false.
        var toggleFill: @Sendable (CGPoint, _ claim: @Sendable () -> Bool) async -> Bool
        var lostAccess: @Sendable () -> Void
        var gaveUp: @Sendable (StopReason) -> Void
    }

    /// Fixed in tests, where nothing may depend on the time or the keyboard.
    struct Mac: Sendable {
        var now: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
        var isEscapeDown: @Sendable () -> Bool = { CGEventSource.keyState(.combinedSessionState, key: 53) }
        /// Seconds between checks while the tap exists. nil never checks.
        var interval: TimeInterval? = 1
        /// How long a press can wait for its window.
        var patience: TimeInterval? = 0.25
    }

    /// `checking` and `ended` leave every event to the apps.
    private enum Phase: Equatable { case off, on, checking(after: TimeInterval), ended }

    private struct Session {
        let id: Int
        let window: any GrabbedWindow
        let frame: CGRect
        let start: CGPoint
        let corner: WindowCorner?
    }

    /// Checks in a row that must find Escape down.
    private static let escapeChecks = 2
    private static let pause: TimeInterval = 1

    private let tap: any PointerTap
    private let windows: any WindowGrabber
    private let mac: Mac
    private let queue = DispatchQueue(label: "jpy.window-drag", qos: .userInteractive)
    /// Apart from `queue`, where a busy app can hold things up, and from the main thread.
    private let watchQueue = DispatchQueue(label: "jpy.window-drag.watch", qos: .userInteractive)

    private let lock = NSLock()
    // Behind `lock`.
    private var phase = Phase.off
    private var decider = DragDecider(modifier: .controlOption)
    private var latest: [Int: CGPoint] = [:]
    private var actions: Actions?
    private var interruptions = TripWire(limit: 3, period: 30)
    /// No one clicks this fast for this long, so more means events are going round.
    private var handedBack = TripWire(limit: 30, period: 10)
    private var escapeCount = 0
    // On `queue`.
    private var session: Session?
    // On the main thread.
    private var watch: (any DispatchSourceTimer)?

    init(tap: any PointerTap = EventTap(), windows: any WindowGrabber = AccessibilityGrabber(), mac: Mac = Mac()) {
        self.tap = tap
        self.windows = windows
        self.mac = mac
    }

    deinit { watch?.cancel() }

    /// Safe to call again with another modifier. False when macOS refuses, or after giving up until `stop`.
    @MainActor
    func start(modifier: DragModifier, actions: Actions) -> Bool {
        let previous = lock.withLock {
            decider.modifier = modifier
            self.actions = actions
            defer { if phase == .off { phase = .on } }
            return phase
        }
        guard previous == .off else { return previous != .ended }
        guard tap.start(handle: { [weak self] in self?.handle($0) ?? false }, interrupted: { [weak self] in self?.interrupted() }) else {
            lock.withLock { (phase, self.actions) = (.off, nil) }
            return false
        }
        startWatching()
        return true
    }

    @MainActor
    func stop() {
        watch?.cancel()
        watch = nil
        // First of all, so a late callback finds nothing to do.
        let clicks: [PointerEvent]? = lock.withLock {
            guard phase != .off else { return nil }
            (phase, actions, escapeCount) = (.off, nil, 0)
            return decider.reset(at: mac.now())
        }
        guard let clicks else { return }
        tap.stop()
        tap.replay(clicks)
        queue.async { self.session = nil }
    }

    /// Lets go of the pointer at once, on whatever thread noticed. The main thread may be busy and tidies up later.
    private func end(_ tell: (Actions) -> Void) {
        let (clicks, actions): ([PointerEvent], Actions?) = lock.withLock {
            guard phase != .off, phase != .ended else { return ([], nil) }
            phase = .ended
            return (decider.reset(at: mac.now()), self.actions)
        }
        guard let actions else { return }
        tap.suspend()
        tap.replay(clicks)
        queue.async { self.session = nil }
        tell(actions)
    }

    // MARK: Watching

    @MainActor
    private func startWatching() {
        guard let interval = mac.interval else { return }
        let timer = DispatchSource.makeTimerSource(queue: watchQueue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.check() }
        timer.resume()
        watch = timer
    }

    /// Runs about once a second: looks for Escape and lost access, and turns the tap on again after an interruption.
    func check() {
        let isDown = mac.isEscapeDown(), now = mac.now()
        let (phase, actions, escapes) = lock.withLock {
            escapeCount = isDown ? escapeCount + 1 : 0
            return (self.phase, self.actions, escapeCount)
        }
        guard let actions else { return }
        if escapes >= Self.escapeChecks { return end { $0.gaveUp(.escape) } }
        guard actions.hasAccess() else { return end { $0.lostAccess() } }
        guard case .checking(let time) = phase, now >= time else { return }
        guard actions.confirmsAccess() else { return end { $0.lostAccess() } }
        // Inside the lock, so an end that comes now is not undone.
        lock.withLock {
            guard self.phase == phase else { return }
            self.phase = .on
            tap.resume()
        }
    }

    // MARK: On the tap's thread

    private func handle(_ event: PointerEvent) -> Bool {
        let now = mac.now()
        let (takes, step, isLooping) = lock.withLock {
            guard phase == .on else { return (false, DragDecider.Step?.none, false) }
            let (takes, step) = decider.handle(event, at: now)
            guard case .giveBack(_, let events) = step else { return (takes, step, false) }
            return (takes, step, handBack(events, at: now))
        }
        switch step {
        case .begin(let id, let gesture, let point):
            if gesture == .fill { fill(id, at: point) } else { queue.async { self.grab(id, gesture, at: point) } }
            if let patience = mac.patience {
                DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + patience) { [weak self] in self?.expire(id) }
            }
        case .drag(let id, let point): post(id, point)
        case .end(let id, let point):
            post(id, point)
            letGo(id)
        case .giveBack(let id, _): letGo(id)
        case nil: break
        }
        if isLooping { end { $0.gaveUp(.trouble) } }
        return takes
    }

    /// Only behind `lock`, so a release handled next follows its press. True when it happens too often.
    private func handBack(_ events: [PointerEvent], at now: TimeInterval) -> Bool {
        tap.replay(events)
        return events.contains { $0.phase == .down } && handedBack.trips(at: now)
    }

    private func letGo(_ id: Int) { queue.async { if self.session?.id == id { self.session = nil } } }

    private func interrupted() {
        let now = mac.now()
        let (clicks, isTooMuch): ([PointerEvent], Bool) = lock.withLock {
            guard phase == .on else { return ([], false) }
            if interruptions.trips(at: now) { return ([], true) }
            phase = .checking(after: now + Self.pause)
            return (decider.reset(at: now), false)
        }
        if isTooMuch { return end { $0.gaveUp(.trouble) } }
        tap.replay(clicks)
        queue.async { self.session = nil }
    }

    /// Only the newest position is worth writing, however many arrive meanwhile.
    private func post(_ id: Int, _ point: CGPoint) {
        let isWaiting = lock.withLock { latest.updateValue(point, forKey: id) != nil }
        if !isWaiting { queue.async { self.write(id) } }
    }

    // MARK: On the queue

    private func grab(_ id: Int, _ gesture: DragDecider.Gesture, at point: CGPoint) {
        guard let actions = lock.withLock({ actions }), actions.hasAccess(), let window = windows.window(at: point),
              gesture == .move || window.canResize else { return fail(id) }
        let frame = window.frame
        guard lock.withLock({ decider.confirm(id) }) else { return }
        session = Session(id: id, window: window, frame: frame, start: point, corner: gesture == .resize ? .nearest(to: point, in: frame) : nil)
    }

    private func write(_ id: Int) {
        guard let point = lock.withLock({ latest.removeValue(forKey: id) }), let session, session.id == id else { return }
        let offset = CGSize(width: point.x - session.start.x, height: point.y - session.start.y)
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
            let isFilled = await actions?.toggleFill(point) { self.lock.withLock { self.decider.confirm(id) } } ?? false
            if isFilled { lock.withLock { decider.finish(id) } } else { fail(id) }
        }
    }

    private func fail(_ id: Int) {
        giveBack { $0.fail(id, at: $1) }
        if let actions = lock.withLock({ actions }), !actions.hasAccess() { end { $0.lostAccess() } }
    }

    /// The app under the pointer takes too long, so the click goes through instead.
    func expire(_ id: Int) { giveBack { $0.expire(id, at: $1) } }

    private func giveBack(_ events: (inout DragDecider, TimeInterval) -> [PointerEvent]) {
        let now = mac.now()
        let isLooping = lock.withLock { handBack(events(&decider, now), at: now) }
        if isLooping { end { $0.gaveUp(.trouble) } }
    }

    /// Waits for the writes asked for so far.
    func settle() { queue.sync {} }
}
