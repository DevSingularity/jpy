import AppKit
import Observation

@MainActor @Observable
final class WindowsModel: ActivityModel {
    let preferences: Preferences
    struct Target: Equatable {
        var pid: pid_t
        var name: String
        var path: String?
    }

    var compact: CompactItem? { nil }
    private(set) var hasAccess = false
    /// The app whose window moves.
    private(set) var target: Target?
    private(set) var front: FrontWindow?
    private(set) var failure: WindowFailure?
    /// Width over height, so the diagrams match the real display.
    private(set) var aspect = 1.6
    private(set) var displayCount = 1

    @ObservationIgnored private let control: any WindowControl
    @ObservationIgnored private let frontApp: @MainActor () -> Target?
    @ObservationIgnored private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var isDemo = false

    init(control: any WindowControl = AccessibilityWindows(), frontApp: @escaping @MainActor () -> Target? = WindowsModel.frontmost,
         preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.control = control
        self.frontApp = frontApp
    }

    func start() {}

    func setVisible(_ visible: Bool) {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        guard visible else { return }
        failure = nil
        refresh()
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification)
        // Sent when the Accessibility list changes, a moment before the new answer is ready.
        observe(DistributedNotificationCenter.default(), .init("com.apple.accessibility.api"), after: .milliseconds(300))
    }

    func loadDemo() {
        isDemo = true
        hasAccess = true
        target = Target(pid: 0, name: "Notes", path: "/System/Applications/Notes.app")
        front = FrontWindow(layout: .leftHalf, canRestore: true)
        displayCount = 2
    }

    /// Moves the front window. Returns false without access, so the caller can show the tile instead.
    @discardableResult
    func perform(_ action: WindowAction) -> Bool {
        guard !isDemo else { return true }
        hasAccess = control.hasAccess()
        guard hasAccess else { return false }
        run { control, pid, displays in try await control.perform(action, pid: pid, displays: displays) }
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
        if hasAccess { run { control, pid, displays in try await control.front(of: pid, displays: displays) } }
    }

    private func run(_ body: @escaping @Sendable (any WindowControl, pid_t, [DisplayArea]) async throws -> FrontWindow) {
        let displays = Self.displays()
        displayCount = displays.count
        if let frame = displays.first?.frame, frame.height > 0 { aspect = frame.width / frame.height }
        let next = frontApp()
        if next != target { front = nil }
        target = next
        guard let next else { return failure = .noWindow }
        let previous = work
        work = Task { [weak self, control] in
            await previous?.value
            do {
                let front = try await body(control, next.pid, displays)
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

    private static func displays() -> [DisplayArea] {
        // The first screen holds the menu bar and the origin.
        let screens = NSScreen.screens
        guard let main = screens.first else { return [] }
        return screens.map { DisplayArea(frame: $0.frame, visible: $0.visibleFrame, safeTop: $0.safeAreaInsets.top, mainHeight: main.frame.maxY) }
    }
}
