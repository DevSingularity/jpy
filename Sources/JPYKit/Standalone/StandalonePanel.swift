import AppKit
import SwiftUI

/// Takes the keyboard without bringing jpy to the front, so it goes back to the same app on closing.
final class StandalonePanel: NSPanel {
    /// Returns false to let the content have the key.
    var escape: () -> Bool = { false }
    var dismiss: () -> Void = {}

    init(title: String, content: some View) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.title = title
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
        let host = FirstClickHost(rootView: content)
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        // While an input method composes, Escape belongs to it.
        let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() == true
        if event.type == .keyDown, event.keyCode == 53, !isComposing, escape() { return }
        super.sendEvent(event)
    }

    /// The Close menu item needs a window with a close button, which this one draws itself.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.charactersIgnoringModifiers == "w",
              event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else { return super.performKeyEquivalent(with: event) }
        dismiss()
        return true
    }
}

/// The first click works at once, also when another app has the keyboard.
private final class FirstClickHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
