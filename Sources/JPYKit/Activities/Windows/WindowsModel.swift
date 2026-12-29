import AppKit
import Observation

@MainActor @Observable
final class WindowsModel: ActivityModel {
    struct Target: Equatable {
        var pid: pid_t
        var name: String
        var path: String?
    }

    enum DragStatus: Equatable { case off, on, needsAccess, refused, gaveUp(WindowDrag.StopReason) }

    let preferences: Preferences
    var compact: CompactItem? { nil }
    private(set) var hasAccess = false
    /// The app whose window moves.
    private(set) var target: Target?
    private(set) var front: FrontWindow?
    private(set) var failure: WindowFailure?
    /// Width over height, so the diagrams match the real display.
    private(set) var aspect = 1.6
    private(set) var displayCount = 1
    private(set) var dragStatus = DragStatus.off
    /// Shortcuts another app holds. Set by whoever owns `HotKeyCenter`.
    var unavailableShortcuts: Set<WindowAction> = []
    /// Pauses the global shortcuts while a new one is recorded.
    @ObservationIgnored var pauseShortcuts: (Bool) -> Void = { _ in }

    @ObservationIgnored private let control: any WindowControl
    @ObservationIgnored private let drag: WindowDrag
    @ObservationIgnored private let frontApp: @MainActor () -> Target?
    @ObservationIgnored private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var accessObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// The tap stays off while this runs.
    @ObservationIgnored private var accessCheck: Task<Void, Never>?
    /// Until someone turns the option on again.
    @ObservationIgnored private var gaveUp: WindowDrag.StopReason?
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isStarted = false
    /// Goes up on every start and stop, so an old observation ends itself.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var askedGap = 0

    /// Sent when the Accessibility list changes, a moment before the new answer is ready.
    private static let accessChanged = Notification.Name("com.apple.accessibility.api")
    private static let accessDelay = Duration.milliseconds(300)
    private static let accessChecks = 5

    init(control: any WindowControl = AccessibilityWindows(), frontApp: @escaping @MainActor () -> Target? = WindowsModel.frontmost,
         preferences: Preferences? = nil, drag: WindowDrag? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.control = control
        self.frontApp = frontApp
        self.drag = drag ?? WindowDrag()
    }

    var options: WindowsOptions { preferences.values.windowsOptions }
    /// Dragging and shortcuts need the component on a page or in the header.
    var isInUse: Bool { preferences.values.inUse.contains(.windows) }

    func start() {
        guard !isDemo, !isStarted else { return }
        isStarted = true
        run += 1
        trackOptions(run)
    }

    func stop() {
        setVisible(false)
        isStarted = false
        run += 1
        syncDragging()
    }

    func setVisible(_ visible: Bool) {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        guard visible, !isDemo else { return }
        failure = nil
        refresh()
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification)
        observe(DistributedNotificationCenter.default(), Self.accessChanged, after: Self.accessDelay)
    }

    func loadDemo() {
        isDemo = true
        hasAccess = true
        target = Target(pid: 0, name: "Notes", path: "/System/Applications/Notes.app")
        front = FrontWindow(layout: .leftHalf, canRestore: true)
        displayCount = 2
    }

    // MARK: Snapping

    /// Moves the front window. Returns false without access, so the caller can show the tile instead.
    @discardableResult
    func perform(_ action: WindowAction) -> Bool { move(action, cycles: false) }

    /// For a global shortcut, where pressing it again can mean the next size.
    @discardableResult
    func performShortcut(_ action: WindowAction) -> Bool { move(action, cycles: options.cyclesSizes) }

    private func move(_ action: WindowAction, cycles: Bool) -> Bool {
        guard !isDemo else { return true }
        hasAccess = control.hasAccess()
        guard hasAccess else { return false }
        ask { control, pid, area in try await control.perform(action, pid: pid, area: area, cycles: cycles) }
        return true
    }

    func requestAccess() {
        guard !isDemo else { return }
        control.requestAccess()
    }

    func isAvailable(_ action: WindowAction) -> Bool {
        switch action {
        case .restore: front?.canRestore == true
        case .nextDisplay: front != nil && displayCount > 1
        default: front != nil
        }
    }

    /// Waits for the move in progress.
    func settle() async { await work?.value }

    private func refresh() {
        hasAccess = control.hasAccess()
        if hasAccess { ask { control, pid, area in try await control.front(of: pid, area: area) } }
        syncDragging()
    }

    private func ask(_ body: @escaping @Sendable (any WindowControl, pid_t, SnapArea) async throws -> FrontWindow) {
        let area = snapArea
        askedGap = options.gap
        displayCount = area.displays.count
        if let frame = area.displays.first?.frame, frame.height > 0 { aspect = frame.width / frame.height }
        let next = frontApp()
        if next != target { front = nil }
        target = next
        guard let next else { return failure = .noWindow }
        let previous = work
        work = Task { [weak self, control] in
            await previous?.value
            do {
                let front = try await body(control, next.pid, area)
                guard let self, target == next else { return }
                self.front = front
                failure = nil
            } catch {
                guard let self, target == next else { return }
                failure = error as? WindowFailure
                if failure == .noWindow { front = nil }
            }
        }
    }

    // MARK: Dragging

    private func trackOptions(_ run: Int) {
        guard run == self.run else { return }
        withObservationTracking { _ = preferences.values } onChange: { [weak self] in
            Task { @MainActor in self?.trackOptions(run) }
        }
        // Whether a window counts as snapped depends on the gap.
        if !observers.isEmpty, options.gap != askedGap { refresh() } else { syncDragging() }
    }

    /// The tap exists only while the component is in use, the option is on and access is granted.
    private func syncDragging() {
        guard isStarted, isInUse, options.dragsWindows else {
            drag.stop()
            accessCheck?.cancel()
            accessCheck = nil
            if let accessObserver { DistributedNotificationCenter.default().removeObserver(accessObserver) }
            accessObserver = nil
            return dragStatus = gaveUp.map(DragStatus.gaveUp) ?? .off
        }
        gaveUp = nil
        watchAccess()
        guard accessCheck == nil else { return }
        hasAccess = control.hasAccess()
        guard hasAccess else {
            drag.stop()
            return dragStatus = .needsAccess
        }
        let control = control
        dragStatus = drag.start(modifier: options.dragModifier, actions: .init(
            hasAccess: { control.hasAccess() },
            confirmsAccess: { control.confirmsAccess() },
            toggleFill: { [weak self] point, claim in
                guard let area = await self?.snapArea else { return false }
                return await control.toggleFill(at: point, area: area, claim: claim)
            },
            lostAccess: { [weak self] in Task { @MainActor in self?.accessMayHaveChanged() } },
            gaveUp: { [weak self] reason in Task { @MainActor in self?.giveUp(reason) } }
        )) ? .on : .refused
    }

    /// Lets go of the pointer before asking what changed. A tap without access can hold up every click.
    private func watchAccess() {
        guard accessObserver == nil else { return }
        accessObserver = DistributedNotificationCenter.default().addObserver(forName: Self.accessChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.accessMayHaveChanged() }
        }
    }

    /// The quick answer can be old, so nothing starts until a real question to another app agrees with it.
    func accessMayHaveChanged() {
        drag.stop()
        accessCheck?.cancel()
        guard isStarted else { return }
        accessCheck = Task { [weak self, control] in
            var agrees = false
            for _ in 0..<Self.accessChecks where !agrees {
                try? await Task.sleep(for: Self.accessDelay)
                guard !Task.isCancelled else { return }
                agrees = await Task.detached { control.hasAccess() == control.confirmsAccess() }.value
            }
            guard let self, !Task.isCancelled else { return }
            accessCheck = nil
            if agrees { return syncDragging() }
            hasAccess = false
            dragStatus = .needsAccess
        }
    }

    /// Saved as off, so opening jpy again does not bring the trouble back.
    private func giveUp(_ reason: WindowDrag.StopReason) {
        gaveUp = reason
        preferences.values.windowsOptions.dragsWindows = false
        syncDragging()
    }

    // MARK: Mac

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, after delay: Duration? = nil) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                if let delay { try? await Task.sleep(for: delay) }
                guard let self, !self.observers.isEmpty else { return }
                self.failure = nil
                self.refresh()
            }
        }
        observers.append((center, token))
    }

    nonisolated static func frontmost() -> Target? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
        return Target(pid: app.processIdentifier, name: app.localizedName ?? "App", path: app.bundleURL?.path)
    }

    private var snapArea: SnapArea {
        // The first screen holds the menu bar and the origin.
        let screens = NSScreen.screens, height = screens.first?.frame.maxY ?? 0
        return SnapArea(displays: screens.map { DisplayArea(frame: $0.frame, visible: $0.visibleFrame, safeTop: $0.safeAreaInsets.top, mainHeight: height) },
                        gap: CGFloat(options.gap))
    }
}
