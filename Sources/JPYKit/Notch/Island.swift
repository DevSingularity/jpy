import AppKit
import SwiftUI

/// Leaves the keyboard with the app in front until someone clicks into something that takes keys.
final class NotchPanel: NSPanel {
    private var lastClick: TimeInterval = -.infinity
    /// Search or the clipboard is on its way, and its field takes the keys.
    private var awaitsField = false
    /// Typed before the field was there. People type on right after the shortcut.
    private var early: [NSEvent] = []
    private var patience: Task<Void, Never>?
    private static let escape: UInt16 = 53

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// Without this AppKit pushes the panel below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Keeps what is typed from here on until there is a new field for it. Not for long, in case none comes, such as when the history cannot be read.
    func awaitField() {
        forgetKeys()
        makeFirstResponder(nil)
        awaitsField = true
        patience = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.handOver() }
        }
    }

    func forgetKeys() {
        patience?.cancel()
        (awaitsField, early, patience) = (false, [], nil)
    }

    private func handOver() {
        let keys = early
        forgetKeys()
        for key in keys { super.sendEvent(key) }
    }

    override func sendEvent(_ event: NSEvent) {
        if awaitsField, [.keyDown, .keyUp].contains(event.type), event.keyCode != Self.escape { return early.append(event) }
        guard event.type == .leftMouseDown || event.type == .leftMouseUp else { return super.sendEvent(event) }
        lastClick = ProcessInfo.processInfo.systemUptime
        super.sendEvent(event)
        // Counted from the end, or a busy Mac uses the time up.
        lastClick = ProcessInfo.processInfo.systemUptime
        // Only now, because AppKit is still deciding about the keyboard while it handles the click.
        guard !isKeyWindow, isVisible, let view = firstResponder as? NSView, view.window === self,
              view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return }
        makeKey()
    }

    /// A button that opens a text field moves the focus there just after the click. A tile that takes the focus by itself gets no keys.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let done = super.makeFirstResponder(responder)
        // In the next turn, because the view that holds the field is still being made.
        if done, awaitsField, firstResponder is NSText { DispatchQueue.main.async { [weak self] in self?.handOver() } }
        if done, !isKeyWindow, responder is NSView, ProcessInfo.processInfo.systemUptime - lastClick < 2 { makeKey() }
        return done
    }

    /// The focus moves once more while the panel closes, and must not take the keyboard back.
    func forgetClick() { lastClick = -.infinity }

    var isTyping: Bool { isKeyWindow && firstResponder is NSTextView }
}

/// The island on one display. Its window is always the size of what it shows, so it never blocks clicks around it.
@MainActor
final class Island {
    let place: IslandPlace
    private(set) var panel = NotchPanel()
    private(set) var display: NotchDisplay
    private let host: IslandHost
    private var wanted = CGRect.zero
    private var shrinkTask: Task<Void, Never>?

    init(display: NotchDisplay, metrics: NotchMetrics, controller: NotchController, view: (IslandPlace) -> NotchRootView) {
        self.display = display
        place = IslandPlace(display: display.id, metrics: metrics)
        host = IslandHost(rootView: view(place))
        host.sizingOptions = []
        let container = IslandContainer(frame: .zero)
        container.controller = controller
        container.island = self
        container.addSubview(host)
        panel.contentView = container
        place.onLayout = { [weak self] in self?.fit($0) }
    }

    /// Freed on another thread while AppKit lays it out, a window ends the app. The queue holds it until the main thread is done.
    deinit { DispatchQueue.main.async { [panel] in _ = panel } }

    func update(display: NotchDisplay, metrics: NotchMetrics, layout: () -> NotchLayout) {
        if place.metrics != metrics { place.metrics = metrics }
        let hasMoved = display != self.display
        self.display = display
        fit(layout(), animated: !hasMoved)
    }

    /// Grows at once so nothing is cut off, shrinks after the closing animation.
    func fit(_ layout: NotchLayout, animated: Bool = true) {
        let target = layout.windowFrame(on: display)
        guard target != wanted || !animated else { return }
        wanted = target
        shrinkTask?.cancel()
        let now = animated && panel.frame.height > 0 ? panel.frame.union(target) : target
        move(to: now)
        guard now != target else { return }
        shrinkTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Theme.settle))
            guard !Task.isCancelled, let self else { return }
            move(to: wanted)
        }
    }

    /// The view stays centred on the camera while the window reaches further on one side.
    private func move(to frame: CGRect) {
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        let axis = display.axis, reach = max(axis - frame.minX, frame.maxX - axis)
        host.frame = CGRect(x: axis - reach - frame.minX, y: 0, width: reach * 2, height: frame.height)
    }

    func hideFromCapture(_ hides: Bool) {
        panel.hideFromCapture(hides) {
            panel = NotchPanel()
            return panel
        }
    }

    func remove() {
        shrinkTask?.cancel()
        panel.orderOut(nil)
    }

    /// Hands the keyboard back to the app in front.
    func releaseKeyboard() {
        panel.forgetClick()
        panel.forgetKeys()
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    func contains(_ point: CGPoint, _ layout: NotchLayout, tolerance: CGFloat = 0, includingBubble: Bool = false) -> Bool {
        var rect = (includingBubble ? layout.windowFrame(on: display) : layout.islandFrame(on: display)).insetBy(dx: -tolerance, dy: -tolerance)
        // The pointer stops exactly on the top edge, which CGRect treats as outside.
        rect.size.height += 2
        return rect.contains(point)
    }
}

private final class IslandHost: NSHostingView<NotchRootView> {
    /// The panel is rarely the key window, and its buttons must still work on the first click.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// SwiftUI asks for the keyboard on every click as soon as anything on the page can have the focus. The panel gives it to what was clicked instead.
    override var needsPanelToBecomeKey: Bool { false }
}

private final class IslandContainer: NSView {
    weak var controller: NotchController?
    weak var island: Island?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .URL, .string] + PasteboardPromise.types)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    private var isDragging = false

    /// Any click on the closed island opens it, except one on the button to join a call.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let island, let controller, let window, !controller.isOpen(on: island) else { return super.hitTest(point) }
        let place = window.convertPoint(toScreen: point)
        // While it closes, the window is still as large as the panel was.
        guard controller.isOnClosed(place, of: island) else { return nil }
        return controller.isOnJoin(place, of: island) ? super.hitTest(point) : self
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        // The second click on Join lands here once the button is gone.
        guard event.clickCount < 2, let island, let window else { return }
        controller?.clicked(on: island, at: window.convertPoint(toScreen: event.locationInWindow))
    }
    override func mouseEntered(with event: NSEvent) { pointerMoved() }
    override func mouseMoved(with event: NSEvent) { pointerMoved() }
    override func mouseExited(with event: NSEvent) { if let island { controller?.pointerLeft(island) } }
    private func pointerMoved() { if let island { controller?.pointerMoved(on: island) } }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Items dragged out of the shelf start inside this window.
        guard sender.draggingSource == nil, let controller, let island, let window else { return [] }
        guard controller.isOpen(on: island) || controller.isOnClosed(window.convertPoint(toScreen: sender.draggingLocation), of: island) else { return [] }
        isDragging = true
        controller.dragEntered(on: island)
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { isDragging ? .copy : draggingEntered(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { isDragging = false; controller?.dragExited() }
    override func draggingEnded(_ sender: NSDraggingInfo) { isDragging = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { controller?.drop(sender.draggingPasteboard) ?? false }
}
