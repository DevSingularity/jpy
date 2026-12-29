import AppKit
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// Without this AppKit pushes the panel below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Hosts the island. The window is always the size of what it shows, so it never blocks clicks around it.
@MainActor
final class NotchController {
    private let services: Services
    private let panel: NotchPanel
    private var hoverTask: Task<Void, Never>?
    private var shrinkTask: Task<Void, Never>?
    private var watcher: Timer?
    private var pointerHasEntered = false
    private var swipe = SwipeTracker()
    private var keyMonitor: Any?
    /// Clicks elsewhere matter only while open.
    private var clickMonitor: Any?
    private var metricWatch: ChoiceWatch<MetricChoices>?
    private var isMenuOpen = false

    private var state: NotchState { services.state }

    /// The preferences that decide where the window goes. The rest change often and never move it.
    private struct MetricChoices: Equatable {
        var display: DisplayChoice
        var hidesInFullscreen: Bool
        var notchHeightAdjustment: Double
        var flatHeight: Double

        init(_ values: PreferenceValues) {
            (display, hidesInFullscreen) = (values.display, values.hidesInFullscreen)
            (notchHeightAdjustment, flatHeight) = (values.notchHeightAdjustment, values.flatHeight)
        }
    }

    init(services: Services, openSettings: @escaping (SettingsSection) -> Void) {
        self.services = services
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 3)

        let container = IslandContainer(frame: .zero)
        container.controller = self
        let host = NSHostingView(rootView: NotchRootView(services: services, openSettings: openSettings, close: { [weak self] in self?.close() }))
        host.sizingOptions = []
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container
    }

    func start() {
        updateMetrics()
        panel.orderFrontRegardless()
        trackLayout()
        trackPrivacy()
        metricWatch = ChoiceWatch { [services] in MetricChoices(services.preferences.values) } onChange: { [weak self] _ in self?.updateMetrics() }
        closeWhenNobodyIsThere()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateMetrics() }
        }
        services.shelf.onDrag = { [weak self] started in started ? self?.open(solo: .shelf) : self?.closeIfPointerOutside() }
        for (name, isOpen) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.isMenuOpen = isOpen }
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    /// Left open, the panel would keep sampling and following the pointer all night.
    func closeWhenNobodyIsThere() {
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        }
    }

    // MARK: Opening and closing

    func open(solo: ActivityID? = nil) {
        hoverTask?.cancel()
        if let solo { state.solo = solo }
        guard state.phase == .closed else { return }
        pointerHasEntered = pointerIsInside(NotchLayout.open(state.metrics))
        resize(to: NotchLayout.open(state.metrics, isTall: state.tall != nil))
        state.phase = .open
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeIfPointerOutside() }
        }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchPointer() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        watcher = timer
    }

    /// Shows a keyboard-first screen, or closes it when it is already up.
    func toggle(_ tall: NotchState.Tall) {
        if state.phase == .open, state.tall == tall { return close() }
        resize(to: .open(state.metrics, isTall: true))
        state.tall = tall
        open()
        panel.makeKey()
    }

    func close() {
        guard state.phase == .open else { return }
        watcher?.invalidate()
        watcher = nil
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
        state.phase = .closed
        state.solo = nil
        state.tall = nil
        state.isDropTarget = false
        // Hands the keyboard back to the app in front.
        if panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    /// True while the pointer or clicks outside are being followed.
    var isWatching: Bool { watcher != nil || clickMonitor != nil }

    func pointerEntered() {
        guard state.phase == .closed, services.preferences.values.opensOnHover else { return }
        hoverTask?.cancel()
        hoverTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(services.preferences.values.hoverDelay))
            // The window is wider than the island while a bubble shows or it is still closing.
            // macOS can leave out the exit when the window shrinks away, so the pointer is checked as well.
            var pace = HoverPace()
            while !Task.isCancelled, state.phase == .closed, panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) {
                if pointerIsInside(services.layout, includingBubble: true) { return open() }
                try? await Task.sleep(for: pace.wait(at: NSEvent.mouseLocation))
            }
        }
    }

    func pointerExited() { hoverTask?.cancel() }

    /// The camera permission prompt sits outside the panel, and closing would cancel the request.
    private var isHeldOpen: Bool { isMenuOpen || state.holds > 0 || state.tall != nil && panel.isKeyWindow && NSEvent.pressedMouseButtons == 0 || services.mirror.phase == .starting }

    private func watchPointer() {
        if pointerIsInside(services.layout, tolerance: 10) {
            pointerHasEntered = true
        } else if pointerHasEntered, !isHeldOpen, NSEvent.pressedMouseButtons == 0, !(panel.firstResponder is NSTextView) {
            close()
        }
    }

    private func closeIfPointerOutside() {
        guard state.phase == .open, !isHeldOpen, !pointerIsInside(services.layout) else { return }
        close()
    }

    private func pointerIsInside(_ layout: NotchLayout, tolerance: CGFloat = 0, includingBubble: Bool = false) -> Bool {
        var rect = frame(for: layout.size).insetBy(dx: -tolerance, dy: -tolerance)
        if includingBubble, layout.hasBubble { rect.size.width += layout.size.height + NotchLayout.bubbleGap }
        // The pointer stops exactly on the top edge, which CGRect treats as outside.
        rect.size.height += 2
        return rect.contains(NSEvent.mouseLocation)
    }

    // MARK: Events

    /// Returns true when the event was used.
    private func handle(_ event: NSEvent) -> Bool {
        guard event.window === panel else { return false }
        if event.type == .keyDown {
            guard event.keyCode == 53, state.phase == .open else { return false }
            if state.tall == .quick, services.quick.escape() { return true }
            if state.tall == .clipboard, services.clipboard.finder.escape() { return true }
            close()
            return true
        }
        let isOpen = state.phase == .open
        switch swipe.consume(event) {
        case .left where isOpen: services.step(by: 1)
        case .right where isOpen: services.step(by: -1)
        case .down where !isOpen: open()
        default: break
        }
        return swipe.isHorizontal && isOpen
    }

    func dragEntered() {
        state.isDropTarget = true
        open(solo: .shelf)
        // Search and the clipboard cover the shelf.
        state.tall = nil
    }

    func dragExited() { state.isDropTarget = false }

    func drop(_ pasteboard: NSPasteboard) -> Bool {
        state.isDropTarget = false
        return services.shelf.accept(pasteboard)
    }

    // MARK: Window

    private var screen: NSScreen? {
        let main = NSScreen.screens.first
        guard services.preferences.values.display == .notch else { return main }
        return NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? main
    }

    private func updateMetrics() {
        guard let screen else { return }
        let values = services.preferences.values
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, values.hidesInFullscreen ? .fullScreenNone : .fullScreenAuxiliary]
        let metrics: NotchMetrics
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            metrics = NotchMetrics(notchWidth: screen.frame.width - left.width - right.width + 2,
                                   height: max(20, screen.safeAreaInsets.top + values.notchHeightAdjustment), hasNotch: true)
        } else {
            metrics = NotchMetrics(notchWidth: 180, height: values.flatHeight, hasNotch: false)
        }
        if metrics != state.metrics { state.metrics = metrics }
        resize(to: services.layout)
    }

    private func frame(for size: CGSize) -> CGRect {
        guard let area = screen?.frame else { return .zero }
        return CGRect(x: (area.midX - size.width / 2).rounded(), y: area.maxY - size.height, width: size.width, height: size.height)
    }

    /// Grows at once so nothing is cut off, shrinks after the closing animation.
    private func resize(to layout: NotchLayout) {
        shrinkTask?.cancel()
        let target = frame(for: layout.windowSize)
        let union = CGSize(width: max(target.width, panel.frame.width), height: max(target.height, panel.frame.height))
        move(to: frame(for: union))
        guard union != target.size else { return }
        shrinkTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Theme.settle))
            guard !Task.isCancelled, let self else { return }
            move(to: frame(for: services.layout.windowSize))
        }
    }

    /// Layout is reported again on every tick of a running timer. Setting the same frame would redraw the window each time.
    private func move(to frame: CGRect) { if panel.frame != frame { panel.setFrame(frame, display: true) } }

    private func trackLayout() {
        withObservationTracking { _ = services.layout } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.resize(to: self.services.layout)
                self.trackLayout()
            }
        }
    }

    /// Recordings skip the panel while a script is on it, where the capture tool honours this.
    private func trackPrivacy() {
        panel.sharingType = withObservationTracking { services.hidesFromCapture } onChange: { [weak self] in
            Task { @MainActor in self?.trackPrivacy() }
        } ? .none : .readOnly
    }
}

/// Follows a moving pointer closely and one left lying next to the island four times a second.
struct HoverPace {
    private var last: CGPoint?
    private var still = 0

    mutating func wait(at point: CGPoint) -> Duration {
        still = point == last ? still + 1 : 0
        last = point
        return .milliseconds(still < 30 ? 60 : 250)
    }
}

/// Turns a two-finger scroll into at most one swipe per gesture.
struct SwipeTracker {
    enum Swipe { case left, right, down }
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
        return nil
    }
}

private final class IslandContainer: NSView {
    weak var controller: NotchController?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .URL, .string] + PasteboardPromise.types)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        controller?.isClosed == true ? self : super.hitTest(point)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { controller?.open() }
    override func mouseEntered(with event: NSEvent) { controller?.pointerEntered() }
    override func mouseExited(with event: NSEvent) { controller?.pointerExited() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Items dragged out of the shelf start inside this window.
        guard sender.draggingSource == nil else { return [] }
        controller?.dragEntered()
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { sender.draggingSource == nil ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { controller?.dragExited() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { controller?.drop(sender.draggingPasteboard) ?? false }
}

extension NotchController {
    var isClosed: Bool { services.state.phase == .closed }
}
