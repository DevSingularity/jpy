import AppKit
import SwiftUI

/// Decides where the island hangs, when it opens and when it closes. One display at a time shows the open panel.
@MainActor
final class NotchController {
    private let services: Services
    private let openSettings: (SettingsSection) -> Void
    private let connected: @MainActor () -> [NotchDisplay]
    private(set) var displays: [NotchDisplay] = []
    private(set) var islands: [CGDirectDisplayID: Island] = [:]
    /// Until then no window reaches the screen.
    private var isStarted = false

    private var hover = HoverIntent()
    private var hoverTask: Task<Void, Never>?
    private var hoverDeadline: TimeInterval?
    private var watcher: Timer?
    private var pointerHasEntered = false
    private var holds = HoldCount()
    private var isMenuOpen = false
    private var swipe = SwipeTracker()
    private var eventMonitor: Any?
    /// Clicks elsewhere matter only while open.
    private var clickMonitor: Any?
    private var choiceWatch: ChoiceWatch<Choices>?
    private var fullscreen: FullscreenWatch?
    private var filled: Set<CGDirectDisplayID> = []
    private var hideTask: Task<Void, Never>?
    private var recovery: Task<Void, Never>?

    private var state: NotchState { services.state }

    /// The preferences that decide where the windows go. The rest change often and never move them.
    private struct Choices: Equatable {
        var display: DisplayChoice
        var hidesInFullscreen: Bool
        var notchHeightAdjustment: Double
        var flatHeight: Double

        init(_ values: PreferenceValues) {
            (display, hidesInFullscreen) = (values.display, values.hidesInFullscreen)
            (notchHeightAdjustment, flatHeight) = (values.notchHeightAdjustment, values.flatHeight)
        }
    }

    init(services: Services, connected: @escaping @MainActor () -> [NotchDisplay] = NotchDisplay.connected, openSettings: @escaping (SettingsSection) -> Void) {
        self.services = services
        self.connected = connected
        self.openSettings = openSettings
        placeIslands()
    }

    func start() {
        isStarted = true
        choiceWatch = ChoiceWatch { [services] in Choices(services.preferences.values) } onChange: { [weak self] in self?.apply($0) }
        trackPrivacy()
        followTheMac()
        services.shelf.onDrag = { [weak self] started in
            guard let self else { return }
            guard started else { return closeIfPointerOutside() }
            // An open shelf window takes the drop.
            if services.standalone.open[.shelf] == nil { show(on: island(for: nil), solo: .shelf) }
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    // MARK: Displays

    /// Gives every chosen display one island and takes the others away.
    func placeIslands() {
        let values = services.preferences.values
        let found = connected()
        // With the lid closed there can be no display for a moment. macOS reports again when one is back.
        guard !found.isEmpty else { return close() }
        displays = found.showing(values.display)
        if state.phase == .open, !displays.contains(where: { $0.id == state.openDisplay }) { close() }
        for (id, island) in islands where !displays.contains(where: { $0.id == id }) {
            island.remove()
            islands[id] = nil
        }
        for display in displays {
            let metrics = display.metrics(values)
            let island = islands[display.id] ?? Island(display: display, metrics: metrics, controller: self) { [services, openSettings] place in
                NotchRootView(services: services, openSettings: openSettings, close: { [weak self] in self?.close() }, place: place)
            }
            islands[display.id] = island
            island.update(display: display, metrics: metrics) { services.layout(at: island.place) }
        }
        if let metrics = primary?.place.metrics, metrics != state.metrics { state.metrics = metrics }
        islands.values.forEach(arrange)
    }

    /// Shows or hides one window, depending on what fills its display.
    private func arrange(_ island: Island) {
        guard isStarted else { return }
        let isFilled = filled.contains(island.display.id), hides = services.preferences.values.hidesInFullscreen
        // Opened on purpose over a fullscreen app, the panel has to be allowed there.
        island.panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle,
                                           hides && !(isFilled && isOpen(on: island)) ? .fullScreenNone : .fullScreenAuxiliary]
        island.panel.sharingType = services.hidesFromCapture ? .none : .readOnly
        if isFilled, !isOpen(on: island) {
            island.panel.orderOut(nil)
        } else {
            island.panel.orderFrontRegardless()
        }
    }

    private func apply(_ choices: Choices) {
        if choices.hidesInFullscreen, fullscreen == nil {
            fullscreen = FullscreenWatch { [weak self] in self?.connected() ?? [] } onChange: { [weak self] in self?.fullscreenChanged() }
        } else if !choices.hidesInFullscreen {
            fullscreen?.stop()
            fullscreen = nil
            filled = []
        }
        placeIslands()
    }

    private func fullscreenChanged() {
        fill(Set((fullscreen?.judge.filled ?? [:]).keys))
    }

    func fill(_ now: Set<CGDirectDisplayID>) {
        let added = now.subtracting(filled)
        filled = now
        if state.phase == .open, let open = state.openDisplay, added.contains(open) { close() }
        islands.values.forEach(arrange)
    }

    private var primary: Island? { displays.first.flatMap { islands[$0.id] } }

    /// Without an event of its own, the panel opens where the pointer is.
    private func island(for window: NSWindow?) -> Island? {
        if let window { return islands.values.first { $0.panel === window } }
        return displays.under(NSEvent.mouseLocation).flatMap { islands[$0.id] } ?? primary
    }

    private var openIsland: Island? { state.phase == .open ? state.openDisplay.flatMap { islands[$0] } : nil }

    func isOpen(on island: Island) -> Bool { services.isOpen(at: island.place) }

    // MARK: Sleep, lock and other apps

    private func followTheMac() {
        observe(NotificationCenter.default, [NSApplication.didChangeScreenParametersNotification]) { $0.placeIslands() }
        observe(NotificationCenter.default, [NSMenu.didBeginTrackingNotification]) { $0.isMenuOpen = true }
        observe(NotificationCenter.default, [NSMenu.didEndTrackingNotification]) { $0.isMenuOpen = false }
        // Settings and other windows of this app do not reach the global click monitor.
        observe(NotificationCenter.default, [NSWindow.didBecomeKeyNotification]) { controller in
            if controller.openIsland?.panel.isKeyWindow == false { controller.closeIfPointerOutside() }
        }
        observe(NSWorkspace.shared.notificationCenter, [NSWorkspace.didActivateApplicationNotification]) { $0.closeIfPointerOutside() }
        observe(NSWorkspace.shared.notificationCenter, [NSWorkspace.activeSpaceDidChangeNotification]) { $0.islands.values.forEach($0.arrange) }
        closeWhenNobodyIsThere()
        observe(NSWorkspace.shared.notificationCenter,
                [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification]) { $0.recover() }
        observe(DistributedNotificationCenter.default(), [Notification.Name("com.apple.screenIsUnlocked")]) { $0.recover() }
    }

    /// Left open, the panel would keep sampling and following the pointer all night.
    func closeWhenNobodyIsThere() {
        observe(NSWorkspace.shared.notificationCenter,
                [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification]) { $0.close() }
        observe(DistributedNotificationCenter.default(), [Notification.Name("com.apple.screenIsLocked")]) { $0.close() }
    }

    /// Displays can come back a moment after the Mac does, so the second look catches what the first one missed.
    func recover() {
        isMenuOpen = false
        recovery?.cancel()
        recovery = Task { [weak self] in
            for wait in [0.0, 2] {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self else { return }
                placeIslands()
                fullscreen?.look()
            }
        }
    }

    private func observe(_ center: NotificationCenter, _ names: [Notification.Name], _ act: @escaping @MainActor (NotchController) -> Void) {
        for name in names {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { act(self) } }
            }
        }
    }

    // MARK: Opening and closing

    /// Asked for from the menu or by a component. It takes the keyboard, so Escape closes it.
    func open(takingKeyboard: Bool = true) {
        show(on: island(for: nil))
        if takingKeyboard { openIsland.map(takeKeyboard) }
    }

    /// Shows a keyboard-first screen, or closes it when it is already up.
    func toggle(_ tall: NotchState.Tall) {
        if state.phase == .open, state.tall == tall { return close() }
        state.tall = tall
        open()
    }

    func show(on island: Island?, solo: ActivityID? = nil) {
        guard let island else { return }
        let tall = state.tall
        if state.phase == .open, !isOpen(on: island) {
            close()
            state.tall = tall
        }
        endHover()
        if let solo { state.solo = solo }
        guard state.phase == .closed else { return }
        holds.open(with: state.holds)
        let layout = NotchLayout.open(island.place.metrics, isTall: state.tall != nil)
        pointerHasEntered = island.contains(NSEvent.mouseLocation, layout)
        island.fit(layout)
        state.openDisplay = island.display.id
        state.phase = .open
        hideTask?.cancel()
        arrange(island)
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

    func close() {
        guard state.phase == .open else { return }
        let island = openIsland
        watcher?.invalidate()
        watcher = nil
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
        state.phase = .closed
        state.solo = nil
        state.tall = nil
        state.isDropTarget = false
        endHover()
        guard let island else { return }
        // Closing with Escape while the pointer rests on the island must not open it again.
        if isReaching(for: island) { hover.block() }
        island.fit(services.layout(at: island.place))
        island.releaseKeyboard()
        guard filled.contains(island.display.id) else { return }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Theme.settle))
            if !Task.isCancelled { self?.arrange(island) }
        }
    }

    private func takeKeyboard(_ island: Island) {
        if isStarted { island.panel.makeKey() }
    }

    /// True while the pointer or clicks outside are being followed.
    var isWatching: Bool { watcher != nil || clickMonitor != nil }

    // MARK: Hover

    /// Follows the pointer only while it moves on the closed island. A resting pointer costs nothing.
    func pointerMoved(on island: Island) {
        guard state.phase == .closed, services.preferences.values.opensOnHover else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let deadline = hover.move(to: NSEvent.mouseLocation, at: now, isInside: isReaching(for: island),
                                  isDragging: NSEvent.pressedMouseButtons != 0 || Self.hasJustDropped, delay: services.preferences.values.hoverDelay)
        guard deadline != hoverDeadline else { return }
        hoverTask?.cancel()
        hoverDeadline = deadline
        guard let deadline else { return }
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, deadline - now)))
            guard !Task.isCancelled, let self, state.phase == .closed, NSEvent.pressedMouseButtons == 0, isReaching(for: island) else { return }
            show(on: island)
        }
    }

    func pointerLeft() { endHover() }

    private func endHover() {
        hoverTask?.cancel()
        (hoverTask, hoverDeadline) = (nil, nil)
        hover = HoverIntent()
    }

    private func isReaching(for island: Island) -> Bool {
        island.contains(NSEvent.mouseLocation, services.layout(at: island.place), includingBubble: true) && !isOnJoin(NSEvent.mouseLocation, of: island)
    }

    /// The button works on its own, so resting on it does not open the panel over it.
    func isOnJoin(_ point: CGPoint, of island: Island) -> Bool {
        services.layout(at: island.place).joinFrame(on: island.display)?.insetBy(dx: 0, dy: -2).contains(point) ?? false
    }

    /// A window dropped at the top edge leaves the pointer on the island.
    private static var hasJustDropped: Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDragged) < 0.3
    }

    /// The camera permission prompt sits outside the panel, and closing would cancel the request.
    private func isHeldOpen() -> Bool {
        isMenuOpen || holds.isHeld(state.holds) || services.mirror.phase == .starting
    }

    private func watchPointer() {
        guard let island = openIsland else { return close() }
        if island.contains(NSEvent.mouseLocation, services.layout(at: island.place), tolerance: 10) {
            pointerHasEntered = true
        } else if pointerHasEntered, !isHeldOpen(), NSEvent.pressedMouseButtons == 0, !island.panel.isTyping, state.tall == nil || !island.panel.isKeyWindow {
            close()
        }
    }

    /// Somebody clicked elsewhere or went to another app.
    private func closeIfPointerOutside() {
        guard let island = openIsland, !isHeldOpen(), !island.contains(NSEvent.mouseLocation, services.layout(at: island.place)) else { return }
        close()
    }

    // MARK: Events

    /// Returns true when the event was used.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window = event.window, let island = island(for: window) else { return false }
        let isOpen = isOpen(on: island)
        if event.type == .keyDown {
            guard event.keyCode == 53, isOpen else { return false }
            if state.tall == .quick, services.quick.escape() { return true }
            if state.tall == .clipboard, services.clipboard.finder.escape() { return true }
            close()
            return true
        }
        switch swipe.consume(event) {
        case .left where isOpen: services.step(by: 1)
        case .right where isOpen: services.step(by: -1)
        case .down where !isOpen: show(on: island)
        default: break
        }
        return swipe.isHorizontal && isOpen
    }

    func dragEntered(on island: Island? = nil) {
        state.isDropTarget = true
        show(on: island ?? self.island(for: nil), solo: .shelf)
        // Search and the clipboard cover the shelf.
        state.tall = nil
    }

    func dragExited() { state.isDropTarget = false }

    func drop(_ pasteboard: NSPasteboard) -> Bool {
        state.isDropTarget = false
        return services.shelf.accept(pasteboard)
    }

    /// Recordings skip the panel while a script is on it, where the capture tool honours this.
    private func trackPrivacy() {
        let hides = withObservationTracking { services.hidesFromCapture } onChange: { [weak self] in
            Task { @MainActor in self?.trackPrivacy() }
        }
        islands.values.forEach { $0.panel.sharingType = hides ? .none : .readOnly }
    }
}
