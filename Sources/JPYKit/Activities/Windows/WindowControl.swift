import AppKit
import ApplicationServices

struct FrontWindow: Equatable, Sendable {
    /// The snapped layout it has now, if any.
    var layout: WindowAction?
    var canRestore: Bool
}

enum WindowFailure: Error, Equatable {
    case noAccess, noWindow, fullScreen, fixed, oneDisplay, nothingToRestore, noOther, otherRefused

    var message: String {
        switch self {
        case .noAccess: "Needs \(AppAccess.system.name)"
        case .noWindow: "No window to move"
        case .fullScreen: "Leave full screen first"
        case .fixed: "This window cannot move"
        case .oneDisplay: "Only one display"
        case .nothingToRestore: "Nothing to restore"
        case .noOther: "No other window here"
        case .otherRefused: "The other app is not allowed"
        }
    }
}

/// Where windows can go, and the space to leave between them.
struct SnapArea: Equatable, Sendable {
    var displays: [DisplayArea]
    var gap: CGFloat = 0
}

/// Reads and moves other apps' windows. Replaced in tests.
protocol WindowControl: Sendable {
    /// To this app, or without one to any app at all.
    func hasAccess(to app: WindowsModel.Target?) -> Bool
    /// For this app, or without one for all of them.
    func requestAccess(to app: WindowsModel.Target?)
    func front(of pid: pid_t, area: SnapArea) async throws -> FrontWindow
    func perform(_ action: WindowAction, pid: pid_t, area: SnapArea, cycles: Bool) async throws -> FrontWindow
}

/// An actor, because Accessibility calls wait for the other app and must stay off the main thread.
actor AccessibilityWindows: WindowControl {
    private var memory = RestoreMemory<AXUIElement>()

    nonisolated func hasAccess(to app: WindowsModel.Target?) -> Bool {
        app.map { AppAccess.system.mayAct(on: $0.id) } ?? (AppAccess.system.reach != .nothing)
    }

    nonisolated func requestAccess(to app: WindowsModel.Target?) { AppAccess.system.request(for: app?.id) }

    func front(of pid: pid_t, area: SnapArea) throws -> FrontWindow {
        let window = try window(of: pid)
        guard let frame = window.frame else { throw WindowFailure.noWindow }
        return describe(window, frame, area)
    }

    func perform(_ action: WindowAction, pid: pid_t, area: SnapArea, cycles: Bool) throws -> FrontWindow {
        let window = try window(of: pid)
        return try action == .sideBySide ? pair(window, of: pid, area: area) : perform(action, on: window, area: area, cycles: cycles)
    }

    private func pair(_ front: AXUIElement, of pid: pid_t, area: SnapArea) throws -> FrontWindow {
        guard let frame = front.frame, let display = WindowGeometry.display(for: frame, in: area.displays) else { throw WindowFailure.noWindow }
        if front.isFullScreen { throw WindowFailure.fullScreen }
        guard front.canSet(kAXPositionAttribute) else { throw WindowFailure.fixed }
        let behind = ListedWindow.behind(ListedWindow(pid: pid, frame: frame), in: ListedWindow.onScreen(), display: display, of: area.displays)
        // Some windows cannot move, and asking an app that hangs takes a second.
        let other = behind.prefix(5).lazy.compactMap { listed in
            AXUIElement.windows(of: listed.pid).first { window in
                window != front && window.frame.map { WindowGeometry.isClose($0, listed.frame, tolerance: 2) } == true && window.canSet(kAXPositionAttribute)
            }
        }.first
        guard let other, let otherFrame = other.frame else {
            let isRefused = behind.prefix(5).contains { AppAccess.system.isRefusal(AXUIElement.focusError(of: $0.pid)) }
            throw isRefused ? WindowFailure.otherRefused : .noOther
        }
        let sides = WindowGeometry.sides(front: frame, other: otherFrame, on: area.displays[display], gap: area.gap)
        _ = try perform(sides.other, on: other, area: area, cycles: false)
        return try perform(sides.front, on: front, area: area, cycles: false)
    }

    private func perform(_ action: WindowAction, on window: AXUIElement, area: SnapArea, cycles: Bool) throws -> FrontWindow {
        let displays = area.displays, gap = area.gap
        guard let before = window.frame, let index = WindowGeometry.display(for: before, in: displays) else { throw WindowFailure.noWindow }
        if window.isFullScreen { throw WindowFailure.fullScreen }
        guard window.canSet(kAXPositionAttribute) else { throw WindowFailure.fixed }

        let target: CGRect, usable: CGRect
        switch action {
        case .restore:
            guard let original = memory.original(window) else { throw WindowFailure.nothingToRestore }
            target = original
            // It may have come from another display.
            usable = displays[WindowGeometry.display(for: original, in: displays) ?? index].usable
        case .nextDisplay:
            guard let next = WindowGeometry.nextDisplay(after: index, in: displays) else { throw WindowFailure.oneDisplay }
            target = WindowGeometry.move(before, from: displays[index], to: displays[next], gap: gap)
            usable = displays[next].usable
        default:
            guard let frame = WindowGeometry.frame(for: action, window: before, on: displays[index], gap: gap, cycles: cycles) else { throw WindowFailure.fixed }
            target = frame
            usable = displays[index].usable
        }

        let inside = action == .restore ? nil : usable.insetBy(dx: gap, dy: gap)
        apply(target, to: window, usable: inside)
        let after = window.frame ?? target
        if WindowGeometry.isRefused(target, before: before, after: after, usable: inside) { throw WindowFailure.fixed }
        if action == .restore { memory.forget(window) } else { memory.snapped(window, from: before, to: after) }
        return describe(window, after, area)
    }

    private func describe(_ window: AXUIElement, _ frame: CGRect, _ area: SnapArea) -> FrontWindow {
        let display = WindowGeometry.display(for: frame, in: area.displays)
        return FrontWindow(layout: display.flatMap { WindowGeometry.layout(of: frame, on: area.displays[$0], gap: area.gap) },
                           canRestore: memory.original(window) != nil)
    }

    private func window(of pid: pid_t) throws -> AXUIElement {
        guard AppAccess.system.reach != .nothing else { throw WindowFailure.noAccess }
        guard let window = AXUIElement.frontWindow(of: pid) else {
            throw AppAccess.system.isRefusal(AXUIElement.focusError(of: pid)) ? WindowFailure.noAccess : .noWindow
        }
        return window
    }

    private func apply(_ target: CGRect, to window: AXUIElement, usable: CGRect?) {
        // Apps animate or ignore changes while this is on, which some assistive tools set.
        let app = window.pid.map(AXUIElementCreateApplication), enhanced = "AXEnhancedUserInterface"
        let wasEnhanced = app?.value(enhanced) as? Bool == true
        if wasEnhanced, let app { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanFalse) }
        defer { if wasEnhanced, let app { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanTrue) } }
        // Size is limited by the display the window is on, so it is set before and after the move.
        window.set(target.size)
        window.set(target.origin)
        window.set(target.size)
        guard let usable, let actual = window.frame, actual.size != target.size else { return }
        window.set(WindowGeometry.origin(for: actual.size, wanted: target, in: usable))
    }
}
