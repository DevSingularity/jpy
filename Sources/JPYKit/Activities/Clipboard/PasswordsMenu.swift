import AppKit

/// Passwords in the menu bar is a program of its own without a place in the Dock. Its window can be used while another app counts as the one in front,
/// and it does not mark what it copies as private, so only the open window tells where a copy came from.
enum PasswordsMenu {
    static let helper = "com.apple.Passwords.MenuBarExtra"
    static let source = ClipboardSource(bundleID: "com.apple.Passwords", name: "Passwords")

    @MainActor static func isOpen() -> Bool {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: helper).map(\.processIdentifier)
        // The list costs more to ask for, and few people use the menu.
        return !running.isEmpty && hasWindow(of: running, in: CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? [])
    }

    /// Its symbol in the menu bar is a window as well, only never this tall.
    static func hasWindow(of pids: [pid_t], in list: [[CFString: Any]]) -> Bool {
        list.contains { info in
            guard let pid = info[kCGWindowOwnerPID] as? pid_t, pids.contains(pid), let bounds = info[kCGWindowBounds] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
            return frame.height > 60
        }
    }
}
