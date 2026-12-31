import ApplicationServices

/// The few Accessibility calls windows need. Each waits for the other app, so never call them on the main thread.
extension AXUIElement {
    private static let patience: Float = 1

    static func frontWindow(of pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, patience)
        return app.element(kAXFocusedWindowAttribute) ?? app.element(kAXMainWindowAttribute)
    }

    static func windows(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, patience)
        let windows = app.value(kAXWindowsAttribute) as? [AXUIElement] ?? []
        windows.forEach { AXUIElementSetMessagingTimeout($0, patience) }
        return windows
    }

    /// What the app says when asked for anything at all.
    static func focusError(of pid: pid_t) -> AXError {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, patience)
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &value)
    }

    var pid: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(self, &pid) == .success ? pid : nil
    }

    var isFullScreen: Bool { value("AXFullScreen") as? Bool == true }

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

    /// `area` is what it may not leave when it refuses the size.
    func place(_ target: CGRect, inside area: CGRect?) {
        // Apps animate or ignore changes while this is on, which some assistive tools set.
        let app = pid.map(AXUIElementCreateApplication), enhanced = "AXEnhancedUserInterface"
        let wasEnhanced = app?.value(enhanced) as? Bool == true
        if wasEnhanced, let app { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanFalse) }
        defer { if wasEnhanced, let app { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanTrue) } }
        // Size is limited by the display the window is on, so it is set before and after the move.
        set(target.size)
        set(target.origin)
        set(target.size)
        guard let area, let actual = frame, actual.size != target.size else { return }
        set(WindowGeometry.origin(for: actual.size, wanted: target, in: area))
    }
}
