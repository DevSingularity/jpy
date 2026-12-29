import AppKit
import ApplicationServices

/// A session event tap on its own thread, so a busy main thread never holds up a click.
final class EventTap: PointerTap, @unchecked Sendable {
    private final class Listener: @unchecked Sendable {
        let handle: @Sendable (PointerEvent) -> Bool
        let interrupted: @Sendable () -> Bool
        var port: CFMachPort?

        init(handle: @escaping @Sendable (PointerEvent) -> Bool, interrupted: @escaping @Sendable () -> Bool) {
            self.handle = handle
            self.interrupted = interrupted
        }
    }

    /// Marks events jpy sends itself.
    private static let mark: Int64 = 0x6A7079
    private static let events: [(CGEventType, PointerEvent.Phase, PointerEvent.Button)] = [
        (.leftMouseDown, .down, .left), (.leftMouseDragged, .dragged, .left), (.leftMouseUp, .up, .left),
        (.rightMouseDown, .down, .right), (.rightMouseDragged, .dragged, .right), (.rightMouseUp, .up, .right),
    ]

    /// Only used from the main thread.
    private var listener: Listener?

    func start(handle: @escaping @Sendable (PointerEvent) -> Bool, interrupted: @escaping @Sendable () -> Bool) -> Bool {
        let listener = Listener(handle: handle, interrupted: interrupted)
        let mask = Self.events.reduce(CGEventMask(0)) { $0 | 1 << $1.0.rawValue }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let listener = Unmanaged<Listener>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if listener.interrupted(), let port = listener.port { CGEvent.tapEnable(tap: port, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard let pointer = EventTap.pointer(event, type), listener.handle(pointer) else { return Unmanaged.passUnretained(event) }
            return nil
        }, userInfo: Unmanaged.passUnretained(listener).toOpaque()) else { return false }
        listener.port = port
        self.listener = listener
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            // Returns once the port is invalid. The thread keeps the listener alive until then.
            withExtendedLifetime(listener) { CFRunLoopRun() }
        }
        thread.name = "jpy.event-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        guard let port = listener?.port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port)
        listener = nil
    }

    func replay(_ events: [PointerEvent]) {
        for event in events {
            guard let type = Self.events.first(where: { $0.1 == event.phase && $0.2 == event.button })?.0,
                  let copy = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: event.point, mouseButton: event.button == .left ? .left : .right) else { continue }
            copy.flags = event.flags
            copy.setIntegerValueField(.mouseEventClickState, value: Int64(event.clicks))
            copy.setIntegerValueField(.eventSourceUserData, value: Self.mark)
            copy.post(tap: .cgSessionEventTap)
        }
    }

    private static func pointer(_ event: CGEvent, _ type: CGEventType) -> PointerEvent? {
        guard let (_, phase, button) = events.first(where: { $0.0 == type }) else { return nil }
        return PointerEvent(phase: phase, button: button, point: event.location, flags: event.flags,
                            clicks: Int(event.getIntegerValueField(.mouseEventClickState)),
                            isReplay: event.getIntegerValueField(.eventSourceUserData) == mark)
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
