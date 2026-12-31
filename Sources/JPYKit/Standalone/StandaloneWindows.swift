import AppKit
import Observation

/// One open component. Its state is its own, so holds and screens never reach the notch.
@MainActor @Observable
final class StandaloneWindow {
    let activity: ActivityID
    let state = NotchState()
    fileprivate(set) var isPinned: Bool

    @ObservationIgnored fileprivate(set) var panel: StandalonePanel!
    @ObservationIgnored fileprivate var watch: ChoiceWatch<Bool>?
    @ObservationIgnored fileprivate var privacy: ChoiceWatch<Bool>?
    /// Where the pointer and the window were when a drag began.
    @ObservationIgnored fileprivate var grab: (pointer: CGPoint, origin: CGPoint)?
    /// The top left before it grew, which can have pushed it up. A drag forgets it.
    @ObservationIgnored fileprivate var cornerBeforeGrowing: CGPoint?
    /// Nobody can see it, so the component rests.
    @ObservationIgnored fileprivate var isResting = false

    init(activity: ActivityID, isPinned: Bool) {
        self.activity = activity
        self.isPinned = isPinned
    }

    /// The clipboard's search button asks for its history. No other component has a second screen.
    var isTall: Bool { activity == .clipboard && state.tall == .clipboard }

    fileprivate func hideFromCapture(_ hides: Bool) {
        panel.hideFromCapture(hides) {
            panel = StandalonePanel(replacing: panel)
            return panel
        }
    }
}

/// Opens any component in a window of its own. Search, shortcuts, links and the notch all end up here.
@MainActor
final class StandaloneWindows {
    /// What reaches the display and the pointer. Replaced in tests.
    @MainActor
    struct Screen {
        var present: (NSPanel) -> Void = { panel in
            let fades = !panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            if fades { panel.alphaValue = 0 }
            panel.orderFrontRegardless()
            guard fades else { return }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        }
        var focus: (NSPanel) -> Void = { $0.makeKey() }
        /// True when the click landed in an app somebody uses, not in a message from macOS.
        var isClickInApp: () -> Bool = ClickedApp.isRegular
        var areas: () -> [CGRect] = { NSScreen.screens.map(\.visibleFrame) }
        /// The display with the keyboard.
        var main: () -> CGRect = { (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero }
        var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    }

    /// Why nobody can see the windows. These overlap: a display wakes while the Mac is still locked.
    enum Absence { case locked, displayOff, otherUser }

    private(set) var open: [ActivityID: StandaloneWindow] = [:]
    var customize: (ActivityID) -> Void = { _ in }

    private unowned let services: Services
    private let screen: Screen
    private var places: WindowPlaces
    private var clickMonitor: Any?
    /// How many drops the shelf had when it opened for a drag. nil when somebody opened it on purpose.
    private var dropsBefore: Int?
    var isWaitingForDrop: Bool { dropsBefore != nil }
    private var dropWait: Task<Void, Never>?
    private var absences: Set<Absence> = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(services: Services, defaults: UserDefaults?, screen: Screen? = nil) {
        self.services = services
        self.screen = screen ?? Screen()
        places = WindowPlaces(defaults: defaults)
    }

    // MARK: Opening and closing

    /// Brings the window forward when it is already open. Beside a drag it comes to the pointer, and its usual place stays saved.
    func show(_ activity: ActivityID, takingKeyboard: Bool = true, besideDragAt pointer: CGPoint? = nil) {
        defer { if takingKeyboard, let window = open[activity] { screen.focus(window.panel) } }
        if let window = open[activity] {
            pointer.map { place(window, beside: $0) }
            return screen.present(window.panel)
        }
        let window = StandaloneWindow(activity: activity, isPinned: places[activity].isPinned)
        window.panel = StandalonePanel(title: activity.title, content: StandaloneView(window: window, services: services, actions: .init(
            pin: { [weak self] in self?.togglePin(activity) }, close: { [weak self] in self?.close(activity) },
            dismiss: { [weak self] in self?.dismiss(activity) }, customize: { [weak self] in self?.customize(activity) },
            drag: { [weak self] in self?.drag(activity) }, drop: { [weak self] in self?.drop(activity) })))
        window.panel.escape = { [weak self] in self?.escape(activity) ?? false }
        window.panel.dismiss = { [weak self] in self?.close(activity) }
        if let pointer { place(window, beside: pointer) } else { place(window) }
        open[activity] = window
        services.viewAppeared(activity)
        window.watch = ChoiceWatch { [unowned window] in window.isTall } onChange: { [weak self, weak window] _ in window.map { self?.resize($0) } }
        if activity == .prompter {
            // Recordings skip the script where the capture tool honours this, as in the notch.
            window.privacy = ChoiceWatch { [services] in services.preferences.values.prompterOptions.hidesFromScreenSharing } onChange: { [weak window] hides in
                window?.hideFromCapture(hides)
            }
        }
        if activity == .capture {
            // Not in jpy's own pictures. It comes back without taking the keyboard, so the text can be pasted at once.
            window.privacy = ChoiceWatch { [services] in services.capture.phase == .selecting } onChange: { [weak self, weak window] hides in
                guard let self, let window else { return }
                if hides { window.panel.orderOut(nil) } else { screen.present(window.panel) }
            }
        } else {
            screen.present(window.panel)
        }
        syncWatching()
    }

    /// For a shaken file. The app it comes from keeps the keyboard.
    func showShelf(besideDragAt pointer: CGPoint) {
        dropWait?.cancel()
        // Shaken again before the last one closed, it still opened for a drag.
        dropsBefore = open[.shelf] == nil || dropsBefore != nil ? services.shelf.drops : nil
        show(.shelf, takingKeyboard: false, besideDragAt: pointer)
    }

    /// Takes the shelf away again when nothing was dropped.
    func dragEnded() {
        guard let dropsBefore else { return }
        // macOS can hand over the drop a moment after the button is up.
        dropWait = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.dropsBefore = nil
            if services.shelf.drops == dropsBefore { close(.shelf) }
        }
    }

    /// For a shortcut, where pressing it again closes the window.
    func toggle(_ activity: ActivityID) { open[activity] == nil ? show(activity) : close(activity) }

    func close(_ activity: ActivityID) {
        guard let window = open.removeValue(forKey: activity) else { return }
        // No fade out: the keyboard goes back to the app in front at once.
        window.panel.putAway()
        services.viewDisappeared(activity)
        syncWatching()
        // Later, because a button inside can be what closed it.
        Task { window.panel.contentView = nil }
    }

    func togglePin(_ activity: ActivityID) {
        guard let window = open[activity] else { return }
        window.isPinned.toggle()
        places[activity].isPinned = window.isPinned
        syncWatching()
    }

    /// Returns false when a pinned window leaves the key to its content.
    private func escape(_ activity: ActivityID) -> Bool {
        guard let window = open[activity] else { return false }
        if window.isTall {
            if !services.clipboard.finder.escape() { window.state.tall = nil }
            return true
        }
        if services.model(for: activity).escape() { return true }
        guard !window.isPinned else { return false }
        close(activity)
        return true
    }

    /// Gives the keyboard back to the app in front, for a paste that no window asked for.
    func releaseKeyboard() {
        if let window = open.values.first(where: \.panel.isKeyWindow) { dismiss(window.activity) }
    }

    /// After a paste. A pinned window stays and only gives the keyboard back.
    private func dismiss(_ activity: ActivityID) {
        guard let window = open[activity] else { return }
        guard window.isPinned else { return close(activity) }
        guard window.panel.isKeyWindow else { return }
        window.panel.orderOut(nil)
        window.panel.orderFrontRegardless()
    }

    /// Permission prompts, the menu bar and the Dock belong to macOS, and answering or using them is not leaving.
    func clickedElsewhere() {
        if screen.isClickInApp() { leave() }
    }

    /// The click monitor never sees clicks in jpy itself, so Settings and the notch count once they take the keyboard.
    func tookKeyboard(_ window: NSWindow) {
        // Sheets and popovers belong to the window they came from.
        let family = sequence(first: window) { $0.sheetParent ?? $0.parent }
        if !family.contains(where: { member in open.values.contains { $0.panel === member } }) { leave() }
    }

    private func leave() {
        for window in open.values where !window.isPinned && !isHeld(window) { close(window.activity) }
    }

    /// Menus, pickers, text being typed, the camera question and a selection on screen sit outside the window or need it to stay.
    private func isHeld(_ window: StandaloneWindow) -> Bool {
        window.state.holds > 0 || window.activity == .mirror && services.mirror.phase == .starting
            || window.activity == .capture && services.capture.phase == .selecting
    }

    // MARK: Placing

    private func place(_ window: StandaloneWindow, beside pointer: CGPoint) {
        window.panel.setFrame(WindowPlacement.frame(size: StandaloneView.size(isTall: window.isTall), beside: pointer,
                                                    areas: screen.areas(), main: screen.main()), display: false)
    }

    private func place(_ window: StandaloneWindow) {
        let others = open.values.filter { $0 !== window }.map { CGPoint(x: $0.panel.frame.minX, y: $0.panel.frame.maxY) }
        window.panel.setFrame(WindowPlacement.frame(size: StandaloneView.size(isTall: window.isTall), corner: places[window.activity].corner,
                                                    startsAtTop: window.activity == .prompter, areas: screen.areas(), main: screen.main(), taken: others), display: false)
    }

    /// Grows downwards and stays on its display, then shrinks back to where it was.
    private func resize(_ window: StandaloneWindow) {
        let size = StandaloneView.size(isTall: window.isTall), frame = window.panel.frame
        guard frame.size != size else { return }
        let corner = CGPoint(x: frame.minX, y: frame.maxY), start = window.cornerBeforeGrowing ?? corner
        window.cornerBeforeGrowing = window.isTall ? corner : nil
        window.panel.setFrame(WindowPlacement.frame(size: size, corner: window.isTall ? corner : start, startsAtTop: false,
                                                    areas: screen.areas(), main: screen.main()), display: true)
        window.panel.invalidateShadow()
    }

    /// Follows the pointer itself. Letting AppKit move the window by its background would also move it under sliders.
    func drag(_ activity: ActivityID) {
        guard let window = open[activity] else { return }
        let pointer = screen.pointer(), grab = window.grab ?? (pointer, window.panel.frame.origin)
        window.grab = grab
        window.cornerBeforeGrowing = nil
        window.panel.setFrameOrigin(CGPoint(x: grab.origin.x + pointer.x - grab.pointer.x, y: grab.origin.y + pointer.y - grab.pointer.y))
    }

    func drop(_ activity: ActivityID) {
        guard let window = open[activity], window.grab != nil else { return }
        window.grab = nil
        places[activity].corner = CGPoint(x: window.panel.frame.minX, y: window.panel.frame.maxY)
    }

    /// A saved spot is kept, so the window returns to a display that comes back.
    func displaysChanged() { open.values.forEach(place) }

    // MARK: Watching

    /// True while clicks in other apps are followed.
    var isWatchingClicks: Bool { clickMonitor != nil }

    private func syncWatching() {
        let wantsClicks = open.values.contains { !$0.isPinned }
        if wantsClicks, clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.clickedElsewhere() }
            }
        } else if !wantsClicks, let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
        if open.isEmpty {
            observers.forEach { $0.0.removeObserver($0.1) }
            observers = []
            absences = []
        } else if observers.isEmpty {
            let workspace = NSWorkspace.shared.notificationCenter
            observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.displaysChanged() }
            observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.rest(.displayOff) }
            observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.wake(.displayOff) }
            observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.rest(.otherUser) }
            observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.wake(.otherUser) }
            observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) { $0.rest(.locked) }
            observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked")) { $0.wake(.locked) }
            observers.append((.default, NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { if let window { self?.tookKeyboard(window) } }
            }))
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor (StandaloneWindows) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        }))
    }

    /// Nobody can see a pinned window now, so its component stops sampling and lets go of the camera.
    func rest(_ absence: Absence) {
        absences.insert(absence)
        for window in open.values {
            guard window.isPinned else { close(window.activity); continue }
            // The shelf samples nothing, and resting would end its undo, for some files the only way back.
            guard window.activity != .shelf, !window.isResting, !services.isDemo else { continue }
            window.isResting = true
            services.model(for: window.activity).setVisible(false)
        }
    }

    func wake(_ absence: Absence) {
        absences.remove(absence)
        guard absences.isEmpty else { return }
        for window in open.values where window.isResting {
            window.isResting = false
            services.model(for: window.activity).setVisible(true)
        }
    }
}
