import AppKit
import ApplicationServices

/// The few Accessibility calls windows need. Each waits for the other app, so never call them on the main thread.
extension AXUIElement {
    static let patience: Float = 1
    /// A held click waits for these answers, so give up on a busy app quickly.
    private static let hurry: Float = 0.25

    /// Its timeout is also the default for every element without its own, so it is set once and the others set theirs.
    private nonisolated(unsafe) static let everything = {
        let element = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(element, hurry)
        return element
    }()

    static func app(_ pid: pid_t, patience: Float = patience) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, patience)
        return app
    }

    /// Reads something from the Dock, which macOS refuses without access. The answer from AXIsProcessTrusted can lag behind.
    static func canReadOtherApps() -> Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return false }
        return app(dock.processIdentifier, patience: hurry).value(kAXRoleAttribute) != nil
    }

    static func frontWindow(of pid: pid_t) -> AXUIElement? {
        let app = app(pid)
        return app.element(kAXFocusedWindowAttribute) ?? app.element(kAXMainWindowAttribute)
    }

    /// The movable window under a point. nil over the desktop, the Dock, the menu bar and jpy itself.
    static func window(at point: CGPoint) -> AXUIElement? {
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &found) == .success, let found, found.pid != getpid() else { return nil }
        AXUIElementSetMessagingTimeout(found, hurry)
        let window = found.isWindow ? found : found.element(kAXWindowAttribute) ?? found.element(kAXTopLevelUIElementAttribute)
        guard let window, window.isWindow, !window.isFullScreen, window.canSet(kAXPositionAttribute) else { return nil }
        return window
    }

    var pid: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(self, &pid) == .success ? pid : nil
    }

    var isFullScreen: Bool { value("AXFullScreen") as? Bool == true }
    private var isWindow: Bool { value(kAXRoleAttribute) as? String == kAXWindowRole }

    func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }

    private func element(_ name: String) -> AXUIElement? {
        guard let value = value(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, Self.patience)
        return element
    }

    func canSet(_ name: String) -> Bool {
        var canSet = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, name as CFString, &canSet) == .success && canSet.boolValue
    }

    var frame: CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = value(kAXPositionAttribute), let extent = value(kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    @discardableResult
    func set(_ size: CGSize) -> Bool {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        return AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, value) == .success
    }

    @discardableResult
    func set(_ origin: CGPoint) -> Bool {
        var origin = origin
        guard let value = AXValueCreate(.cgPoint, &origin) else { return false }
        return AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, value) == .success
    }
}
