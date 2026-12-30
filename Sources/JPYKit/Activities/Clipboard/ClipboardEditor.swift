import AppKit
import SwiftUI

/// Changes a copy before it is pasted. Plain text, with focus from the first frame.
struct ClipboardEditor: NSViewRepresentable {
    @Binding var text: String
    let perform: (ClipboardCommand) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = EditorView(frame: .zero)
        view.delegate = context.coordinator
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        // What was copied stays as it was, apart from what the person types.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: Theme.margin - 5, height: Theme.margin)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.font = context.environment.letters.font(size: 13)
        view.textColor = .white
        view.setAccessibilityLabel("Text to edit")
        view.string = text

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? EditorView else { return }
        view.perform = perform
        view.setSignal(Theme.cyan, in: context.environment)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ClipboardEditor
        init(_ parent: ClipboardEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { parent.text = view.string }
        }
    }

    final class EditorView: NSTextView {
        var perform: (ClipboardCommand) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }

        /// Return starts a new line here, so Command Return finishes. The app has no Undo menu to do the rest.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard event.type == .keyDown, modifiers.subtracting(.shift) == .command else { return super.performKeyEquivalent(with: event) }
            let isShiftDown = modifiers.contains(.shift)
            if ClipboardCommand.returns.contains(event.keyCode) {
                perform(isShiftDown ? .useOther : .use)
            } else if event.charactersIgnoringModifiers?.lowercased() == "z" {
                isShiftDown ? undoManager?.redo() : undoManager?.undo()
            } else {
                return super.performKeyEquivalent(with: event)
            }
            return true
        }

        override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
    }
}
