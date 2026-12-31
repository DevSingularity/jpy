import AppKit
import ApplicationServices

/// An open window of another app. Replaced in tests.
protocol OpenWindow {
    var app: String { get }
    var title: String? { get }
    var frame: CGRect? { get }
    /// `area` is what it may not leave when it refuses the size.
    func place(_ target: CGRect, inside area: CGRect?)
}

/// Reads and moves the windows of a scene. An actor, because every question waits for another app.
actor SceneKeeper {
    struct Answer: Equatable, Sendable {
        var placed: Int
        var total: Int
    }

    private let open: @Sendable () -> [any OpenWindow]
    /// Where the windows of the last scene stood before it.
    private var before: (scene: WindowScene, windows: [any OpenWindow])?

    init(open: @escaping @Sendable () -> [any OpenWindow] = { AccessibleWindow.onScreen() }) { self.open = open }

    /// nil when no window is open.
    func scene(_ id: WindowScene.ID, named name: String, on displays: [SceneDisplay]) -> WindowScene? {
        let windows = read(for: id).map(\.saved)
        return windows.isEmpty || displays.isEmpty ? nil : WindowScene(id: id, name: name, displays: displays, windows: windows)
    }

    func bringBack(_ scene: WindowScene, on displays: [SceneDisplay], gap: CGFloat) -> Answer {
        let found = read(for: scene.id), places = scene.places(on: displays, gap: gap)
        let pairs = scene.matches(in: found.map(\.saved), at: places).enumerated().compactMap { saved, index in index.map { (found[$0], places[saved]) } }
        let isExact = scene.hasSameDisplays(as: displays)
        let placed = pairs.filter { Self.move($0.0.window, to: $0.1, on: isExact ? [] : displays) }.map(\.0)
        if !placed.isEmpty {
            before = (WindowScene(name: scene.name, displays: displays, windows: placed.map(\.saved)), placed.map(\.window))
        }
        return Answer(placed: placed.count, total: scene.windows.count)
    }

    /// Once. The windows are the same ones, so nothing has to be recognised.
    func undo(on displays: [SceneDisplay], gap: CGFloat) -> Answer {
        guard let (scene, windows) = before else { return Answer(placed: 0, total: 0) }
        before = nil
        let isExact = scene.hasSameDisplays(as: displays)
        let placed = zip(windows, scene.places(on: displays, gap: gap)).filter { Self.move($0, to: $1, on: isExact ? [] : displays) }
        return Answer(placed: placed.count, total: windows.count)
    }

    private func read(for scene: WindowScene.ID) -> [(window: any OpenWindow, saved: WindowScene.Window)] {
        open().prefix(WindowScene.windowLimit).compactMap { window in
            window.frame.map { (window, WindowScene.Window(app: window.app, mark: WindowScene.mark(window.title, in: scene), frame: $0)) }
        }
    }

    /// Whether it stands there now, also when it did before. Without displays it goes exactly there.
    private static func move(_ window: any OpenWindow, to target: CGRect, on displays: [SceneDisplay]) -> Bool {
        guard let before = window.frame else { return false }
        if WindowGeometry.isClose(before, target, tolerance: 1) { return true }
        let areas = displays.map(\.area), area = WindowGeometry.display(for: target, in: areas).map { areas[$0].usable }
        window.place(target, inside: area)
        guard let after = window.frame else { return false }
        return !WindowGeometry.isRefused(target, before: before, after: after, usable: area)
    }
}

/// The real one.
struct AccessibleWindow: OpenWindow {
    let app: String
    let element: AXUIElement

    var title: String? { element.value(kAXTitleAttribute) as? String }
    var frame: CGRect? { element.frame }
    func place(_ target: CGRect, inside area: CGRect?) { element.place(target, inside: area) }

    /// On the desktops people see now, without hidden apps, minimized windows, full screen and jpy itself.
    static func onScreen() -> [any OpenWindow] {
        guard AppAccess.system.reach != .nothing else { return [] }
        var asked: Set<pid_t> = []
        return ListedWindow.onScreen().map(\.pid).filter { asked.insert($0).inserted }.flatMap { pid -> [AccessibleWindow] in
            guard let app = NSRunningApplication(processIdentifier: pid), let id = app.bundleIdentifier ?? app.bundleURL?.path,
                  AppAccess.system.mayAct(on: app.bundleIdentifier) else { return [] }
            return windows(of: pid, app: id)
        }
    }

    static func windows(of pid: pid_t, app: String) -> [AccessibleWindow] {
        AXUIElement.windows(of: pid).filter(isOrdinary).map { AccessibleWindow(app: app, element: $0) }
    }

    /// No palettes, sheets or pop-ups.
    private static func isOrdinary(_ window: AXUIElement) -> Bool {
        window.value(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole && window.value(kAXMinimizedAttribute) as? Bool != true
            && !window.isFullScreen && window.canSet(kAXPositionAttribute)
    }
}
