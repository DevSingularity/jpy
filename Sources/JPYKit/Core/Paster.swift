import AppKit

/// Puts content on the pasteboard, then pastes it into the app in front when allowed.
@MainActor
struct Paster {
    /// jpy's own writes carry this type, so the clipboard history can skip them.
    static let ownType = NSPasteboard.PasteboardType("dev.devsingularity.jpy.own")

    /// The app in front. Tests put a text view of their own there.
    @MainActor
    struct Front {
        var canPaste: () -> Bool = { Paster.canPaste }
        var pasteboard: () -> NSPasteboard = { Clipboard.general }
        var isAccepted: () async -> Bool = { await AppAccess.system.isAccepted(by: NSWorkspace.shared.frontmostApplication?.processIdentifier) }
        var pressKeys: () -> Void = Paster.pressCommandV
        var stepBack: (Int) -> Void = Paster.pressLeft
    }

    let preferences: Preferences
    var front = Front()
    /// Closes the panel, which hands the keyboard back to the front app.
    let dismiss: () -> Void

    /// What Return does. False when it can only copy.
    var pastes: Bool { preferences.values.pastesDirectly && front.canPaste() }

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

    /// `stepsBack` moves the caret back into what was pasted.
    func paste(stepsBack: Int = 0, _ write: (NSPasteboard) -> Void) {
        Clipboard.write(to: front.pasteboard(), isOwn: true, write)
        dismiss()
        guard preferences.values.pastesDirectly else { return }
        guard front.canPaste() else { return Self.onlyCopied() }
        Task {
            // The front app needs a moment to get key focus back.
            try? await Task.sleep(for: .milliseconds(80))
            guard await front.isAccepted() else { return Self.onlyCopied() }
            front.pressKeys()
            // Further than anybody writes behind a caret, and holding the left arrow that long would be felt.
            guard (1...Self.longestStep).contains(stepsBack) else { return }
            try? await Task.sleep(for: .milliseconds(120))
            front.stepBack(stepsBack)
        }
    }

    private static let longestStep = 2000

    private static func pressCommandV() { press(9, .maskCommand) }
    private static func pressLeft(_ times: Int) { for _ in 0..<times { press(123, [.maskNumericPad, .maskSecondaryFn]) } }

    private static func press(_ key: CGKeyCode, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }
}
