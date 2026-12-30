import AppKit

extension NSPanel {
    /// Keeps the panel out of recordings, or lets it back in. macOS hides a window only once: after it has been shown again,
    /// hiding it does nothing and nothing says so. `replace` then makes a new panel the owner uses from there on.
    func hideFromCapture(_ hides: Bool, replace: () -> NSPanel) {
        guard !hides else { return sharingType = .none }
        // This stays none on a panel that was hidden at any time.
        if sharingType == .none { handOver(to: replace()) }
    }

    private func handOver(to new: NSPanel) {
        let content = contentView, focus = Focus(self), hadKeyboard = isKeyWindow
        new.collectionBehavior = collectionBehavior
        new.setFrame(frame, display: false)
        contentView = nil
        new.contentView = content
        if isVisible { new.orderFrontRegardless() }
        if hadKeyboard { new.makeKey() }
        focus?.restore(in: new)
        putAway()
    }

    /// A fade in nobody can see never ends, and macOS keeps the window until it does. Only a new animation replaces it.
    func putAway() {
        orderOut(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0; animator().alphaValue = 1 }
    }
}

/// The view with the typing focus and what is selected in it. A window lends text fields its own editor, so there the field counts.
@MainActor
private struct Focus {
    let view: NSView
    let selection: NSRange?

    init?(_ window: NSWindow) {
        let editor = window.firstResponder as? NSTextView
        guard let view = editor?.isFieldEditor == true ? editor?.delegate as? NSView : window.firstResponder as? NSView else { return nil }
        self.view = view
        selection = editor?.selectedRange()
    }

    func restore(in window: NSWindow) {
        guard view.window === window, window.makeFirstResponder(view), let selection, let editor = window.firstResponder as? NSTextView,
              selection.upperBound <= (editor.string as NSString).length else { return }
        editor.setSelectedRange(selection)
    }
}
