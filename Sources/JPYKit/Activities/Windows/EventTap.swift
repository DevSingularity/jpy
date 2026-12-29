import AppKit
import ApplicationServices

/// A session event tap on its own thread, so a busy main thread never holds up a click.
final class EventTap: PointerTap, @unchecked Sendable {
    /// The calls that reach the Mac. Replaced in tests, which must never create a real tap.
    struct Mac: Sendable {
        var create: @Sendable (CGEventMask, @escaping CGEventTapCallBack, UnsafeMutableRawPointer) -> CFMachPort? = { mask, callback, context in
            CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: context)
        }
        var enable: @Sendable (CFMachPort, Bool) -> Void = { CGEvent.tapEnable(tap: $0, enable: $1) }
        var post: @Sendable (CGEvent) -> Void = { $0.post(tap: .cgSessionEventTap) }
    }

    private final class Listener: @unchecked Sendable {
        let handle: @Sendable (PointerEvent) -> Bool
        let interrupted: @Sendable () -> Void
        private let lock = NSLock()
        private var loop: CFRunLoop?

        init(handle: @escaping @Sendable (PointerEvent) -> Bool, interrupted: @escaping @Sendable () -> Void) {
            self.handle = handle
            self.interrupted = interrupted
        }

        /// Returns once the port is invalid and `end` was called, in either order.
        func run(_ source: CFRunLoopSource?) {
            let loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            lock.withLock { self.loop = loop }
            CFRunLoopRun()
            lock.withLock { self.loop = nil }
        }

        /// An idle loop does not notice that its port is gone.
        func end() { lock.withLock { if let loop { CFRunLoopStop(loop) } } }
    }

    /// Marks events jpy sends itself. They also carry its process ID, in case something on the way drops one of the two.
    private static let mark: Int64 = 0x6A7079
    private static let events: [(CGEventType, PointerEvent.Phase, PointerEvent.Button)] = [
        (.leftMouseDown, .down, .left), (.leftMouseDragged, .dragged, .left), (.leftMouseUp, .up, .left),
        (.rightMouseDown, .down, .right), (.rightMouseDragged, .dragged, .right), (.rightMouseUp, .up, .right),
    ]

    private let mac: Mac
    private let lock = NSLock()
    // Behind `lock`.
    private var running: (listener: Listener, port: CFMachPort)?

    init(mac: Mac = Mac()) { self.mac = mac }

    func start(handle: @escaping @Sendable (PointerEvent) -> Bool, interrupted: @escaping @Sendable () -> Void) -> Bool {
        let listener = Listener(handle: handle, interrupted: interrupted)
        let mask = Self.events.reduce(CGEventMask(0)) { $0 | 1 << $1.0.rawValue }
        guard let port = mac.create(mask, { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let listener = Unmanaged<Listener>.fromOpaque(context).takeUnretainedValue()
            // It stays off. Turning it on again is decided elsewhere, never here.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { listener.interrupted() }
            guard let pointer = EventTap.pointer(event, type), listener.handle(pointer) else { return Unmanaged.passUnretained(event) }
            return nil
        }, Unmanaged.passUnretained(listener).toOpaque()) else { return false }
        lock.withLock { running = (listener, port) }
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        // Keeps the listener alive while a callback can still arrive.
        let thread = Thread { withExtendedLifetime(listener) { listener.run(source) } }
        thread.name = "jpy.event-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        lock.withLock {
            guard let (listener, port) = running else { return }
            running = nil
            mac.enable(port, false)
            CFMachPortInvalidate(port)
            listener.end()
        }
    }

    func suspend() { enable(false) }
    func resume() { enable(true) }

    private func enable(_ isOn: Bool) { lock.withLock { if let port = running?.port { mac.enable(port, isOn) } } }

    func replay(_ events: [PointerEvent]) { events.compactMap(Self.copy).forEach(mac.post) }

    // MARK: Events

    static func pointer(_ event: CGEvent, _ type: CGEventType) -> PointerEvent? {
        guard let (_, phase, button) = events.first(where: { $0.0 == type }) else { return nil }
        let isReplay = event.getIntegerValueField(.eventSourceUserData) == mark || event.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid())
        return PointerEvent(phase: phase, button: button, point: event.location, flags: event.flags,
                            clicks: Int(event.getIntegerValueField(.mouseEventClickState)), isReplay: isReplay,
                            original: isReplay ? nil : event.copy().map(PointerEvent.Original.init))
    }

    /// Ready to post, and marked twice.
    static func copy(_ event: PointerEvent) -> CGEvent? {
        guard let copy = event.original?.event.copy() ?? rebuilt(event) else { return nil }
        copy.setIntegerValueField(.eventSourceUserData, value: mark)
        copy.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(getpid()))
        return copy
    }

    private static func rebuilt(_ event: PointerEvent) -> CGEvent? {
        guard let type = events.first(where: { $0.1 == event.phase && $0.2 == event.button })?.0,
              let copy = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: event.point, mouseButton: event.button == .left ? .left : .right) else { return nil }
        copy.flags = event.flags
        copy.setIntegerValueField(.mouseEventClickState, value: Int64(event.clicks))
        return copy
    }
}

struct AccessibilityGrabber: WindowGrabber {
    private struct Window: GrabbedWindow {
        let element: AXUIElement
        let frame: CGRect
        var canResize: Bool { element.canSet(kAXSizeAttribute) }

        func move(to origin: CGPoint) -> Bool { element.set(origin) }

        func resize(to size: CGSize, keeping corner: WindowCorner, of frame: CGRect) -> Bool {
            guard element.set(size) else { return false }
            guard corner != .bottomRight else { return true }
            // The app may have settled on another size.
            return element.set(corner.origin(for: element.frame?.size ?? size, resizing: frame))
        }
    }

    func window(at point: CGPoint) -> (any GrabbedWindow)? {
        AXUIElement.window(at: point).flatMap { element in element.frame.map { Window(element: element, frame: $0) } }
    }
}
