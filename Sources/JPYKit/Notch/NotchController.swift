import AppKit
import SwiftUI

private extension NSView {
    /// A list longer than its tile, or a script, that takes a vertical scroll at this point of the window.
    func scrolls(at point: CGPoint) -> Bool {
        guard !isHiddenOrHasHiddenAncestor, convert(bounds, to: nil).contains(point) else { return false }
        if self is ScriptPointer.Catcher { return true }
        if let scroll = self as? NSScrollView, let document = scroll.documentView, document.frame.height > scroll.contentSize.height + 1 { return true }
        return subviews.contains { $0.scrolls(at: point) }
    }
}

extension Services {
    /// With the other option of the shelf, it is open before the file gets here. Not in use, it opens nothing.
    var growsForFiles: Bool {
        preferences.values.growsForFiles && !(preferences.values.shelfOptions.opensOnDrag == .always && preferences.values.running.contains(.shelf))
    }
}

/// Decides where the island hangs, when it opens and when it closes. One display at a time shows the open panel.
@MainActor
final class NotchController {
    private let services: Services
    private let openSettings: (SettingsSection) -> Void
    private let connected: @MainActor () -> [NotchDisplay]
    private let pointer: Pointer
    private(set) var displays: [NotchDisplay] = []
    private(set) var islands: [CGDirectDisplayID: Island] = [:]
    /// Until then no window reaches the screen.
    private var isStarted = false

    private let hover = HoverDelay()
    private let outside = OutsideWatch()
    private var leaving = Leaving()
    private var landing: LandingWatch?
    private var landingWatch: ChoiceWatch<Bool>?
    private let feel: @MainActor () -> Void
    private var holds = HoldCount()
    private var isMenuOpen = false
    /// By a click, a swipe, a shortcut or the menu. The pointer resting on the camera is no reason to take a key from the app in front.
    private var isWanted = false
    private let escapeKey: EscapeKey
    private var swipe = SwipeTracker()
    private var isOpeningClick = false
    private var eventMonitor: Any?
    private var choiceWatch: ChoiceWatch<Choices>?
    /// Keeps the notch out of jpy's own pictures.
    private var pictureWatch: ChoiceWatch<Bool>?
    private var fullscreen: FullscreenWatch?
    private var filled: Set<CGDirectDisplayID> = []
    private(set) lazy var alerts = FullscreenAlerts(services: services, filled: { [weak self] in self?.filled ?? [] }) { [weak self] in
        guard let self else { return }
        islands.values.forEach(arrange)
    }
    private var hideTasks: [CGDirectDisplayID: Task<Void, Never>] = [:]
    /// Outlives the script by the time it takes to fade.
    private var hidesFromCapture = false
    private var privacy: ChoiceWatch<Bool>?
    private var revealTask: Task<Void, Never>?
    private var closedAt: TimeInterval = -.infinity
    private var recovery: Task<Void, Never>?

    private var state: NotchState { services.state }

    /// The preferences that decide where the windows go. The rest change often and never move them.
    private struct Choices: Equatable {
        var display: DisplayChoice
        var hidesInFullscreen: Bool
        var notchHeightAdjustment: Double
        var flatHeight: Double
        var tucksAway: Bool
        var letters: AppearanceOptions.Letters
        var outline: AppearanceOptions.Outline

        init(_ values: PreferenceValues) {
            (display, hidesInFullscreen) = (values.display, values.hidesInFullscreen)
            (notchHeightAdjustment, flatHeight, tucksAway) = (values.notchHeightAdjustment, values.flatHeight, values.tucksAway)
            (letters, outline) = (values.appearanceOptions.letters, values.appearanceOptions.outline)
        }
    }

    init(services: Services, connected: @escaping @MainActor () -> [NotchDisplay] = NotchDisplay.connected, pointer: Pointer = Pointer(),
         escapeKey: EscapeKey = EscapeKey(), feel: @escaping @MainActor () -> Void = NotchController.tapTrackpad, openSettings: @escaping (SettingsSection) -> Void) {
        self.services = services
        self.connected = connected
        self.pointer = pointer
        self.escapeKey = escapeKey
        self.feel = feel
        self.openSettings = openSettings
        placeIslands()
        escapeKey.press = { [weak self] in self?.escape() }
    }

    func start() {
        isStarted = true
        choiceWatch = ChoiceWatch { [services] in Choices(services.preferences.values) } onChange: { [weak self] in self?.apply($0) }
        privacy = ChoiceWatch { [services] in services.hidesFromCapture } onChange: { [weak self] in self?.scriptIsShown($0) }
        pictureWatch = ChoiceWatch { [weak self] in self?.isPictured == true } onChange: { [weak self] _ in self?.islands.values.forEach { self?.arrange($0) } }
        alerts.start()
        services.devices.canBeSeen = { [weak self] in self?.isInSight ?? true }
        services.hardware.canBeSeen = { [weak self] in self?.isInSight ?? true }
        followTheMac()
        rehearse()
        landingWatch = ChoiceWatch { [services] in services.growsForFiles } onChange: { [weak self] in self?.watchFiles($0) }
        services.shelf.onDrag = { [weak self] drag in
            guard let self else { return }
            switch drag {
            // An open shelf window takes the drop.
            case .started: if services.standalone.open[.shelf] == nil { show(on: island(for: nil), solo: .shelf) }
            case .shaken(let point): services.standalone.showShelf(besideDragAt: point)
            case .ended:
                closeIfPointerOutside()
                services.standalone.dragEnded()
            }
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown, .leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
        }
    }

    /// The first drawing of the panel has much to set up. Done once ahead, out of sight, nobody waits for it.
    private func rehearse() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, state.phase == .closed, closedAt == -.infinity, let primary else { return }
            let panel = PanelView(services: services, metrics: primary.place.metrics, openSettings: { _ in }, close: {}, isRehearsal: true)
            let host = NSHostingView(rootView: panel.appearance(services.preferences.values.appearanceOptions, hasCamera: primary.place.metrics.hasNotch).environment(\.colorScheme, .dark))
            // Never shown. Symbols and letters are prepared for the sharpness of the display it is on, and only inside a window.
            let window = NSWindow(contentRect: CGRect(origin: primary.panel.frame.origin, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            host.bitmapImageRepForCachingDisplay(in: host.bounds).map { host.cacheDisplay(in: host.bounds, to: $0) }
            window.contentView = nil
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
            // Closing over a full screen app looks again a moment later, and would bring it back.
            hideTasks.removeValue(forKey: id)?.cancel()
            island.remove()
            islands[id] = nil
        }
        for display in displays {
            let metrics = display.metrics(values)
            let island = islands[display.id] ?? Island(display: display, metrics: metrics, controller: self) { [services, openSettings] place in
                NotchRootView(services: services, openSettings: openSettings, close: { [weak self] in self?.close() },
                              open: { [weak self] in self?.islands[place.display].map { self?.openShown(on: $0) } }, place: place)
            }
            islands[display.id] = island
            island.update(display: display, metrics: metrics) { services.layout(at: island.place) }
        }
        if let metrics = primary?.place.metrics, metrics != state.metrics { state.metrics = metrics }
        islands.values.forEach(arrange)
    }

    /// Shows or hides one window, depending on what fills its display.
    private func arrange(_ island: Island) {
        let isFilled = filled.contains(island.display.id), hides = services.preferences.values.hidesInFullscreen
        let isOver = isFilled && (isOpen(on: island) || alerts.shown.contains(island.display.id))
        if island.place.showsOnlyAlerts != isFilled { island.place.showsOnlyAlerts = isFilled }
        // Out of sight, the view does not report its size.
        if isOver { island.fit(services.layout(at: island.place)) }
        guard isStarted else { return }
        // Opened on purpose over a fullscreen app, or there for a call, the panel has to be allowed there.
        island.panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle,
                                           hides && !isOver ? .fullScreenNone : .fullScreenAuxiliary]
        if hidesFromCapture { island.hideFromCapture(true) }
        if isFilled && !isOver || isPictured {
            island.panel.orderOut(nil)
        } else {
            island.panel.orderFrontRegardless()
        }
    }

    /// jpy stays out of its own pictures.
    var isPictured: Bool { services.capture.phase == .selecting }

    private func apply(_ choices: Choices) {
        if choices.hidesInFullscreen, fullscreen == nil {
            fullscreen = FullscreenWatch { [weak self] in self?.connected() ?? [] } onChange: { [weak self] in self?.fullscreenChanged() }
        } else if !choices.hidesInFullscreen {
            fullscreen?.stop()
            fullscreen = nil
            filled = []
            alerts.look()
            services.alerts.look()
            noteSight()
        }
        placeIslands()
    }

    private func fullscreenChanged() {
        fill(Set((fullscreen?.judge.filled ?? [:]).keys))
    }

    func fill(_ now: Set<CGDirectDisplayID>) {
        let added = now.subtracting(filled)
        filled = now
        alerts.look()
        services.alerts.look()
        if state.phase == .open, let open = state.openDisplay, added.contains(open) { close() }
        islands.values.forEach(arrange)
        noteSight()
    }

    /// What only the closed notch shows is not read while nobody can see it.
    private func noteSight(isGone: Bool = false) {
        let isSeen = !isGone && isInSight
        if services.preferences.isNotchSeen != isSeen { services.preferences.isNotchSeen = isSeen }
    }

    /// Alerts show on a closed island, and not behind a full screen app.
    var alertDisplays: [NotchDisplay] { displays.filter { !filled.contains($0.id) && openIsland?.display.id != $0.id } }

    /// False while no island can show an alert, and while the Mac is locked or its display is off.
    var isInSight: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool != true && alertDisplays.contains { CGDisplayIsAsleep($0.id) == 0 }
    }

    private var primary: Island? { displays.first.flatMap { islands[$0.id] } }

    /// Without an event of its own, the panel opens where the pointer is.
    private func island(for window: NSWindow?) -> Island? {
        if let window { return islands.values.first { $0.panel === window } }
        return displays.under(pointer.location()).flatMap { islands[$0.id] } ?? primary
    }

    private var openIsland: Island? { state.phase == .open ? state.openDisplay.flatMap { islands[$0] } : nil }

    func isOpen(on island: Island) -> Bool { services.isOpen(at: island.place) }

    // MARK: Sleep, lock and other apps

    private func followTheMac() {
        observe(NotificationCenter.default, [NSApplication.didChangeScreenParametersNotification]) { $0.placeIslands() }
        observe(NotificationCenter.default, [NSMenu.didBeginTrackingNotification]) { $0.menu(isOpen: true) }
        observe(NotificationCenter.default, [NSMenu.didEndTrackingNotification]) { $0.menu(isOpen: false) }
        // Settings and other windows of this app do not reach the global click monitor.
        observe(NotificationCenter.default, [NSWindow.didBecomeKeyNotification]) { controller in
            if controller.openIsland?.panel.isKeyWindow == false { controller.closeIfPointerOutside() }
            controller.syncEscape()
        }
        // Until the next turn the old window still counts as the one with the keyboard.
        observe(NotificationCenter.default, [NSWindow.didResignKeyNotification]) { controller in
            Task {
                controller.keyboardLeft()
                controller.syncEscape()
            }
        }
        observe(NSWorkspace.shared.notificationCenter, [NSWorkspace.didActivateApplicationNotification]) { $0.closeIfPointerOutside() }
        observe(NotificationCenter.default, [.NSProcessInfoPowerStateDidChange]) { $0.services.preferences.savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        observe(NSWorkspace.shared.notificationCenter, [NSWorkspace.activeSpaceDidChangeNotification]) { $0.islands.values.forEach($0.arrange) }
        closeWhenNobodyIsThere()
        observe(NSWorkspace.shared.notificationCenter,
                [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification]) { $0.recover() }
        observe(DistributedNotificationCenter.default(), [Notification.Name("com.apple.screenIsUnlocked")]) { $0.recover() }
    }

    /// Left open, the panel would keep sampling and following the pointer all night.
    func closeWhenNobodyIsThere() {
        observe(NSWorkspace.shared.notificationCenter,
                [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification]) { $0.nobodyIsThere() }
        observe(DistributedNotificationCenter.default(), [Notification.Name("com.apple.screenIsLocked")]) { $0.nobodyIsThere() }
    }

    private func nobodyIsThere() {
        close()
        // The lock screen gets the release of the button, so nobody else says that the file is gone.
        fileMoved(isNear: false)
        noteSight(isGone: true)
        services.capture.callOff()
    }

    /// Displays can come back a moment after the Mac does, so the second look catches what the first one missed.
    func recover() {
        menu(isOpen: false)
        recovery?.cancel()
        recovery = Task { [weak self] in
            for wait in [0.0, 2] {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self else { return }
                placeIslands()
                fullscreen?.look()
                noteSight()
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
        show(on: island(for: nil), onPurpose: true)
        if takingKeyboard { openIsland.map(takeKeyboard) }
    }

    /// Shows a keyboard-first screen, or closes it when it is already up.
    func toggle(_ tall: NotchState.Tall) {
        if state.phase == .open, state.tall == tall { return close() }
        state.tall = tall
        if let panel = island(for: nil)?.panel {
            panel.awaitField()
            // Before anything is drawn, because until then letters go to the app in front.
            if isStarted, panel.isVisible { panel.makeKey() }
        }
        open()
    }

    /// Opens on what the closed island shows at this point.
    func openShown(on island: Island, at point: CGPoint? = nil, onPurpose: Bool = true) {
        let layout = services.layout(at: island.place)
        let isOnBubble = layout.hasBubble && point.map { $0.x > layout.islandFrame(on: island.display).maxX } == true
        let activity = state.phase == .closed ? services.activityToOpen(onBubble: isOnBubble, at: island.place) : nil
        activity.map(services.present)
        show(on: island, onPurpose: onPurpose)
    }

    func show(on island: Island?, solo: ActivityID? = nil, onPurpose: Bool = false) {
        guard let island else { return }
        let tall = state.tall
        if state.phase == .open, !isOpen(on: island) {
            close()
            state.tall = tall
        }
        hover.end()
        defer { if onPurpose { want() } }
        if let solo { state.solo = solo }
        guard state.phase == .closed else { return }
        // A view still fading out gives its hold back in a moment, so that one is not forgotten.
        if ProcessInfo.processInfo.systemUptime - closedAt > Theme.settle { holds.open(with: state.holds) }
        let layout = NotchLayout.open(island.place.metrics, isTall: state.tall != nil)
        leaving = Leaving(hasEntered: island.contains(pointer.location(), layout))
        // In case macOS never said that somebody is back.
        if !services.preferences.isNotchSeen { noteSight() }
        island.fit(layout)
        state.openDisplay = island.display.id
        state.visit += 1
        state.phase = .open
        state.landing = nil
        hideTasks[island.display.id]?.cancel()
        arrange(island)
        outside.start(onClick: { [weak self] in self?.closeIfPointerOutside() }, onTick: { [weak self] in self?.watchPointer() })
    }

    func close() {
        guard state.phase == .open else { return }
        let island = openIsland
        outside.stop()
        isWanted = false
        syncEscape()
        closedAt = ProcessInfo.processInfo.systemUptime
        state.close()
        hover.end()
        guard let island else { return }
        // Closing with Escape while the pointer rests on the island must not open it again.
        if isReaching(for: island) { hover.block() }
        island.fit(services.layout(at: island.place))
        island.releaseKeyboard()
        guard filled.contains(island.display.id) else { return }
        hideTasks[island.display.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Theme.settle))
            if !Task.isCancelled { self?.arrange(island) }
        }
    }

    private func takeKeyboard(_ island: Island) {
        if isStarted { island.panel.makeKey() }
    }

    /// Any window of this app with the keyboard gets the key by itself, such as a file picker, and so does an open menu.
    var takesEscape: Bool {
        isWanted && !isMenuOpen && openIsland?.panel.isKeyWindow == false && NSApplication.shared.keyWindow == nil
    }

    private func want() {
        isWanted = state.phase == .open
        syncEscape()
    }

    private func menu(isOpen: Bool) {
        isMenuOpen = isOpen
        syncEscape()
    }

    private func syncEscape() { escapeKey.take(isStarted && takesEscape) }

    /// One step back: what is open on the page, then the panel.
    func escape() {
        guard state.phase == .open else { return }
        switch state.tall {
        case .quick where services.quick.escape(), .clipboard where services.clipboard.finder.escape(), nil where services.escape(): break
        default: close()
        }
    }

    /// True while the pointer or clicks outside are being followed.
    var isWatching: Bool { outside.isRunning }

    // MARK: Hover

    /// Follows the pointer only while it moves on the closed island. A resting pointer costs nothing.
    func pointerMoved(on island: Island) {
        guard state.phase == .closed, services.preferences.values.opensOnHover else { return }
        hover.move(to: pointer.location(), isInside: isReaching(for: island), isDragging: pointer.isPressed() || pointer.hasJustDropped(),
                   delay: services.preferences.values.hoverDelay) { [weak self] in
            guard let self, state.phase == .closed, !pointer.isPressed(), isReaching(for: island) else { return }
            openShown(on: island, at: pointer.location(), onPurpose: false)
            tap()
        }
    }

    /// Taking the window away and back for the keyboard can look like leaving.
    func pointerLeft(_ island: Island) {
        if !isReaching(for: island) { hover.end() }
    }

    private func isReaching(for island: Island) -> Bool {
        isOnClosed(pointer.location(), of: island) && !isOnJoin(pointer.location(), of: island)
    }

    /// The island or its bubble, whatever size the window still has.
    func isOnClosed(_ point: CGPoint, of island: Island) -> Bool {
        island.contains(point, services.layout(at: island.place), includingBubble: true)
    }

    /// The button works on its own, so resting on it does not open the panel over it.
    func isOnJoin(_ point: CGPoint, of island: Island) -> Bool {
        services.layout(at: island.place).joinFrame(on: island.display)?.insetBy(dx: 0, dy: -2).contains(point) ?? false
    }

    /// The camera permission prompt sits outside the panel, and closing would cancel the request.
    private func isHeldOpen() -> Bool {
        isMenuOpen || holds.isHeld(state.holds) || services.mirror.phase == .starting
    }

    func watchPointer() {
        guard let island = openIsland else { return close() }
        let isInside = island.contains(pointer.location(), services.layout(at: island.place), tolerance: 10)
        let mayClose = !isHeldOpen() && !pointer.isPressed() && !island.panel.isTyping && (state.tall == nil || !island.panel.isKeyWindow)
        if leaving.look(isInside: isInside, mayClose: mayClose) { close() }
    }

    /// A text view keeps the focus after the keyboard went to another app, and a note holds the panel for as long as it has it.
    func keyboardLeft() {
        guard state.tall == nil, let panel = openIsland?.panel, !panel.isKeyWindow, NSApplication.shared.keyWindow == nil, panel.firstResponder is NSTextView else { return }
        panel.makeFirstResponder(nil)
        leaving = Leaving(hasEntered: true)
    }

    /// Somebody clicked elsewhere or went to another app.
    private func closeIfPointerOutside() {
        guard let island = openIsland, !isHeldOpen(), !island.contains(pointer.location(), services.layout(at: island.place)) else { return }
        close()
    }

    // MARK: Events

    func clicked(on island: Island, at point: CGPoint) {
        openShown(on: island, at: point)
        isOpeningClick = true
    }

    /// Returns true when the event was used.
    func handle(_ event: NSEvent) -> Bool {
        guard let window = event.window, let island = island(for: window) else { return false }
        let isOpen = isOpen(on: island)
        // Hovering opens before the click arrives, so a click on the panel says the same as one on the closed island.
        if event.type == .leftMouseDown {
            if isOpen { want() }
            if event.clickCount < 2 { isOpeningClick = false }
            // The second click of two is not for the button that is under it by now.
            return isOpen && isOpeningClick
        }
        if event.type == .keyDown {
            // Escape belongs to the input method while it composes a word.
            guard event.keyCode == 53, isOpen, (window.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
            escape()
            return true
        }
        // Search and the clipboard have no pages, and lists that scroll.
        let hasPages = isOpen && state.tall == nil
        let direction = swipe.consume(event)
        if isOpen, direction != nil { want() }
        switch direction {
        case .left where hasPages: services.step(by: 1)
        case .right where hasPages: services.step(by: -1)
        case .down where !isOpen:
            openShown(on: island, at: pointer.location())
            tap()
        case .up where hasPages: swipeUp(on: island, over: window.contentView, at: event.locationInWindow)
        default: break
        }
        return swipe.isHorizontal && hasPages
    }

    func dragEntered(on island: Island? = nil) {
        // Search and the clipboard cover the shelf.
        state.tall = nil
        let isNew = state.phase == .closed
        show(on: island ?? self.island(for: nil), solo: .shelf)
        state.isDropTarget = true
        if isNew { tap() }
    }

    /// The counterpart of the swipe down. What scrolls under the fingers keeps the gesture.
    func swipeUp(on island: Island, over content: NSView?, at point: CGPoint) {
        guard !isHeldOpen(), !island.panel.isTyping, content?.scrolls(at: point) != true else { return }
        close()
    }

    /// A finger is on the trackpad while it hovers, swipes or drags. After a click it would be lost in the click.
    private func tap() {
        if services.preferences.values.tapsTrackpad { feel() }
    }

    nonisolated static let tapTrackpad: @MainActor () -> Void = { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }

    // MARK: Files on their way

    private func watchFiles(_ wants: Bool) {
        landing?.stop()
        landing = nil
        fileMoved(isNear: false)
        guard wants else { return }
        landing = LandingWatch { [weak self] in self.map { $0.islandNear($0.pointer.location()) != nil } ?? false } onChange: { [weak self] in self?.fileMoved(isNear: $0) }
    }

    /// Close enough to mean the notch, and a little further before it shrinks again.
    private func islandNear(_ point: CGPoint) -> Island? {
        // A display above this one is near too, but a file there is on its way elsewhere.
        guard let display = displays.under(point), !filled.contains(display.id), let island = islands[display.id] else { return nil }
        let reach: CGFloat = state.landing == display.id ? 60 : 40
        return NotchLayout.landing(island.place.metrics).islandFrame(on: display).insetBy(dx: -reach, dy: -reach).contains(point) ? island : nil
    }

    func fileMoved(isNear: Bool) {
        let near = isNear && state.phase == .closed ? islandNear(pointer.location())?.display.id : nil
        if state.landing != near { state.landing = near }
    }

    func dragExited() { state.isDropTarget = false }

    func drop(_ pasteboard: NSPasteboard) -> Bool {
        state.isDropTarget = false
        return services.shelf.accept(pasteboard)
    }

    /// Recordings skip the panel while a script is on it, where the capture tool honours this.
    private func scriptIsShown(_ hides: Bool) {
        revealTask?.cancel()
        guard !hides, hidesFromCapture else { return setHidesFromCapture(hides) }
        revealTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Theme.settle))
            if !Task.isCancelled { self?.setHidesFromCapture(false) }
        }
    }

    private func setHidesFromCapture(_ hides: Bool) {
        hidesFromCapture = hides
        islands.values.forEach { $0.hideFromCapture(hides) }
    }
}
