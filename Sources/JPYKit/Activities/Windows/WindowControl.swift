import AppKit
import ApplicationServices

struct FrontWindow: Equatable, Sendable {
    /// The snapped layout it has now, if any.
    var layout: WindowAction?
    var canRestore: Bool
}

enum WindowFailure: Error, Equatable {
    case noAccess, noWindow, fullScreen, fixed, oneDisplay, nothingToRestore

    var message: String {
        switch self {
        case .noAccess: "Needs Accessibility"
        case .noWindow: "No window to move"
        case .fullScreen: "Leave full screen first"
        case .fixed: "This window cannot move"
        case .oneDisplay: "Only one display"
        case .nothingToRestore: "Nothing to restore"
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
    func hasAccess() -> Bool
    /// Slower and never out of date. Not for the main thread.
    func confirmsAccess() -> Bool
    func requestAccess()
    func front(of pid: pid_t, area: SnapArea) async throws -> FrontWindow
    func perform(_ action: WindowAction, pid: pid_t, area: SnapArea, cycles: Bool) async throws -> FrontWindow
    /// Fills the display with the window under the pointer, or puts it back. False when there is no such window.
    /// `claim` is asked right before the window moves, which must stay on false.
    func toggleFill(at point: CGPoint, area: SnapArea, claim: @Sendable () -> Bool) async -> Bool
}

/// An actor, because Accessibility calls wait for the other app and must stay off the main thread.
actor AccessibilityWindows: WindowControl {
    private var memory = RestoreMemory<AXUIElement>()

    nonisolated func hasAccess() -> Bool { AXIsProcessTrusted() }
    nonisolated func confirmsAccess() -> Bool { AXIsProcessTrusted() && AXUIElement.canReadOtherApps() }

    nonisolated func requestAccess() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func front(of pid: pid_t, area: SnapArea) throws -> FrontWindow {
        let window = try window(of: pid)
        guard let frame = window.frame else { throw WindowFailure.noWindow }
        return describe(window, frame, area)
    }

    func perform(_ action: WindowAction, pid: pid_t, area: SnapArea, cycles: Bool) throws -> FrontWindow {
        try perform(action, on: window(of: pid), area: area, cycles: cycles)
    }

    func toggleFill(at point: CGPoint, area: SnapArea, claim: @Sendable () -> Bool) -> Bool {
        guard AXIsProcessTrusted(), let window = AXUIElement.window(at: point), let frame = window.frame else { return false }
        let isFull = describe(window, frame, area).layout == .fill
        guard claim() else { return false }
        // Full already with nowhere to go back to: the click is used, but nothing moves.
        if isFull, memory.original(window) == nil { return true }
        return (try? perform(isFull ? .restore : .fill, on: window, area: area, cycles: false)) != nil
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

        apply(target, to: window, usable: action == .restore ? nil : usable.insetBy(dx: gap, dy: gap))
        let after = window.frame ?? target
        guard !WindowGeometry.isClose(after, before, tolerance: 1) || WindowGeometry.isClose(target, before, tolerance: 1) else { throw WindowFailure.fixed }
        if action == .restore { memory.forget(window) } else { memory.snapped(window, from: before, to: after) }
        return describe(window, after, area)
    }

    private func describe(_ window: AXUIElement, _ frame: CGRect, _ area: SnapArea) -> FrontWindow {
        let display = WindowGeometry.display(for: frame, in: area.displays)
        return FrontWindow(layout: display.flatMap { WindowGeometry.layout(of: frame, on: area.displays[$0], gap: area.gap) },
                           canRestore: memory.original(window) != nil)
    }

    private func window(of pid: pid_t) throws -> AXUIElement {
        guard AXIsProcessTrusted() else { throw WindowFailure.noAccess }
        guard let window = AXUIElement.frontWindow(of: pid) else { throw WindowFailure.noWindow }
        return window
    }

    private func apply(_ target: CGRect, to window: AXUIElement, usable: CGRect?) {
        // Apps animate or ignore changes while this is on, which some assistive tools set.
        let app = window.pid.map { AXUIElement.app($0) }, enhanced = "AXEnhancedUserInterface"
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
