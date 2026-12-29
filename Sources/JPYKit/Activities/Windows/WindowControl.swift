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

/// Reads and moves other apps' windows. Replaced in tests.
protocol WindowControl: Sendable {
    func hasAccess() -> Bool
    func requestAccess()
    func front(of pid: pid_t, displays: [DisplayArea]) async throws -> FrontWindow
    func perform(_ action: WindowAction, pid: pid_t, displays: [DisplayArea]) async throws -> FrontWindow
}

/// An actor, because Accessibility calls wait for the other app and must stay off the main thread.
actor AccessibilityWindows: WindowControl {
    private var memory = RestoreMemory<AXUIElement>()

    nonisolated func hasAccess() -> Bool { AXIsProcessTrusted() }

    nonisolated func requestAccess() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func front(of pid: pid_t, displays: [DisplayArea]) throws -> FrontWindow {
        let window = try window(of: pid)
        guard let frame = frame(of: window) else { throw WindowFailure.noWindow }
        return describe(window, frame, displays)
    }

    func perform(_ action: WindowAction, pid: pid_t, displays: [DisplayArea]) throws -> FrontWindow {
        let window = try window(of: pid)
        guard let before = frame(of: window), let index = WindowGeometry.display(for: before, in: displays) else { throw WindowFailure.noWindow }
        if value(window, "AXFullScreen") as? Bool == true { throw WindowFailure.fullScreen }
        var canMove = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &canMove)
        guard canMove.boolValue else { throw WindowFailure.fixed }

        let target: CGRect, usable: CGRect
        switch action {
        case .restore:
            guard let original = memory.original(window) else { throw WindowFailure.nothingToRestore }
            target = original
            // It may have come from another display.
            usable = displays[WindowGeometry.display(for: original, in: displays) ?? index].usable
        case .nextDisplay:
            guard let next = WindowGeometry.nextDisplay(after: index, in: displays) else { throw WindowFailure.oneDisplay }
            target = WindowGeometry.move(before, from: displays[index], to: displays[next])
            usable = displays[next].usable
        default:
            guard let frame = WindowGeometry.frame(for: action, window: before, on: displays[index]) else { throw WindowFailure.fixed }
            target = frame
            usable = displays[index].usable
        }

        let app = AXUIElementCreateApplication(pid)
        apply(target, to: window, of: app, usable: action == .restore ? nil : usable)
        let after = frame(of: window) ?? target
        guard !WindowGeometry.isClose(after, before, tolerance: 1) || WindowGeometry.isClose(target, before, tolerance: 1) else { throw WindowFailure.fixed }
        if action == .restore { memory.forget(window) } else { memory.snapped(window, from: before, to: after) }
        return describe(window, after, displays)
    }

    private func describe(_ window: AXUIElement, _ frame: CGRect, _ displays: [DisplayArea]) -> FrontWindow {
        let display = WindowGeometry.display(for: frame, in: displays)
        return FrontWindow(layout: display.flatMap { WindowGeometry.layout(of: frame, on: displays[$0]) }, canRestore: memory.original(window) != nil)
    }

    // MARK: Accessibility

    private func window(of pid: pid_t) throws -> AXUIElement {
        guard AXIsProcessTrusted() else { throw WindowFailure.noAccess }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let value = value(app, name), CFGetTypeID(value) == AXUIElementGetTypeID() {
                let window = value as! AXUIElement
                AXUIElementSetMessagingTimeout(window, 1)
                return window
            }
        }
        throw WindowFailure.noWindow
    }

    private func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = value(window, kAXPositionAttribute), let extent = value(window, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private func apply(_ target: CGRect, to window: AXUIElement, of app: AXUIElement, usable: CGRect?) {
        // Apps animate or ignore changes while this is on, which some assistive tools set.
        let enhanced = "AXEnhancedUserInterface"
        let wasEnhanced = value(app, enhanced) as? Bool == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanFalse) }
        defer { if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanTrue) } }
        // Size is limited by the display the window is on, so it is set before and after the move.
        set(target.size, on: window)
        set(target.origin, on: window)
        set(target.size, on: window)
        guard let usable, let actual = frame(of: window), actual.size != target.size else { return }
        set(WindowGeometry.origin(for: actual.size, wanted: target, in: usable), on: window)
    }

    private func set(_ size: CGSize, on window: AXUIElement) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) }
    }

    private func set(_ origin: CGPoint, on window: AXUIElement) {
        var origin = origin
        if let value = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) }
    }
}
