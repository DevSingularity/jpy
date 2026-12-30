import AppKit
import ApplicationServices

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
        var pressKeys: () -> Void = Paster.pressCommandV
    }

    let preferences: Preferences
    var front = Front()
    /// Closes the panel, which hands the keyboard back to the front app.
    let dismiss: () -> Void

    static var canPaste: Bool { AXIsProcessTrusted() }
    /// Says that Command V is still needed. Set once at launch.
    static var onlyCopied: () -> Void = {}

    func paste(_ write: (NSPasteboard) -> Void) {
        Clipboard.write(to: front.pasteboard(), isOwn: true, write)
        dismiss()
        guard preferences.values.pastesDirectly else { return }
        guard front.canPaste() else { return Self.onlyCopied() }
        Task {
            // The front app needs a moment to get key focus back.
            try? await Task.sleep(for: .milliseconds(80))
            front.pressKeys()
        }
    }

    private static func pressCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}
