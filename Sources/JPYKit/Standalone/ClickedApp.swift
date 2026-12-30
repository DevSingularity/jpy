import AppKit

/// Whose window is under the pointer. Reads the window list without titles, which needs no permission.
enum ClickedApp {
    /// Apps with a place in the Dock. macOS shows its permission prompts from helpers that have none.
    @MainActor static func isRegular() -> Bool {
        let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard number > 0, let pid = owner(of: CGWindowID(number)) else { return true }
        return NSRunningApplication(processIdentifier: pid).map { $0.activationPolicy == .regular } ?? false
    }

    static func owner(of window: CGWindowID) -> pid_t? {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String: Any]]
        return list?.first?[kCGWindowOwnerPID as String] as? pid_t
    }
}
