import AppKit
import ApplicationServices

/// Puts content on the pasteboard, then pastes it into the app in front when allowed.
@MainActor
struct Paster {
    /// jpy's own writes carry this type, so the clipboard history can skip them.
    static let ownType = NSPasteboard.PasteboardType("dev.devsingularity.jpy.own")

    let preferences: Preferences
    /// Closes the panel, which hands the keyboard back to the front app.
    let dismiss: () -> Void

    static var canPaste: Bool { AXIsProcessTrusted() }

    func paste(_ write: (NSPasteboard) -> Void) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        write(pasteboard)
        pasteboard.addTypes([Self.ownType], owner: nil)
        pasteboard.setData(Data(), forType: Self.ownType)
        dismiss()
        guard preferences.values.pastesDirectly, Self.canPaste else { return }
        Task {
            // The front app needs a moment to get key focus back.
            try? await Task.sleep(for: .milliseconds(80))
            let source = CGEventSource(stateID: .combinedSessionState)
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: isDown)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }
}
