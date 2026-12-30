import AppKit

/// Puts content on the pasteboard, then pastes it into the app in front when allowed.
@MainActor
struct Paster {
    /// jpy's own writes carry this type, so the clipboard history can skip them.
    static let ownType = NSPasteboard.PasteboardType("dev.devsingularity.jpy.own")

    let preferences: Preferences
    /// Closes the panel, which hands the keyboard back to the front app.
    let dismiss: () -> Void

    /// Into the app in front. With jpy itself in front it says whether pasting is allowed at all.
    static var canPaste: Bool {
        let front = NSWorkspace.shared.frontmostApplication, access = AppAccess.system
        return front == nil || front == .current ? access.reach != .nothing : access.mayAct(on: front?.bundleIdentifier)
    }

    /// For the app in front when the others are chosen one by one, otherwise for all of them.
    static func requestAccess() {
        let front = NSWorkspace.shared.frontmostApplication, access = AppAccess.system
        access.request(for: access.reach == .chosenApps && front != .current ? front?.bundleIdentifier : nil)
    }

    /// Says that Command V is still needed. Set once at launch.
    static var onlyCopied: () -> Void = {}

    func paste(_ write: (NSPasteboard) -> Void) {
        Clipboard.write(isOwn: true, write)
        dismiss()
        guard preferences.values.pastesDirectly else { return }
        guard Self.canPaste else { return Self.onlyCopied() }
        Task {
            // The front app needs a moment to get key focus back.
            try? await Task.sleep(for: .milliseconds(80))
            guard await AppAccess.system.isAccepted(by: NSWorkspace.shared.frontmostApplication?.processIdentifier) else { return Self.onlyCopied() }
            let source = CGEventSource(stateID: .combinedSessionState)
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: isDown)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }
}
