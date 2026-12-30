import AppKit
import SwiftUI

struct PlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    /// Changes when another note opens, so undo and the cursor start fresh.
    var document: Int
    /// Where the cursor starts in a document that just opened.
    var cursor: Int
    var fontSize: CGFloat
    var placeholder: String
    var checksSpelling: Bool
    var onCursorChange: (Int) -> Void
    var onSizeStep: (Int) -> Void
    var onFocusChange: (Bool) -> Void
    /// The view was made, or somebody clicked into it.
    var onUse: (NoteTextView) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        let textView = NoteTextView.make()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.font = Self.roundedFont(size: fontSize)
        textView.textColor = .white
        textView.insertionPointColor = NSColor(Theme.yellow)
        textView.selectedTextAttributes = [
            .backgroundColor: NSColor(Theme.yellow).withAlphaComponent(0.28),
            .foregroundColor: NSColor.white,
        ]
        textView.setAccessibilityLabel("Note")
        scrollView.documentView = textView
        onUse(textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NoteTextView else { return }
        textView.placeholder = placeholder
        textView.onSizeStep = onSizeStep
        textView.onFocusChange = { [weak textView, onFocusChange, onUse] focused in
            if focused, let textView { onUse(textView) }
            onFocusChange(focused)
        }
        if textView.isContinuousSpellCheckingEnabled != checksSpelling { textView.isContinuousSpellCheckingEnabled = checksSpelling }
        if textView.font?.pointSize != fontSize {
            textView.font = Self.roundedFont(size: fontSize)
            textView.styleChecklists()
        }

        let isNewDocument = context.coordinator.document != document
        guard isNewDocument || textView.string != text else { return }
        context.coordinator.document = document
        context.coordinator.isUpdating = true
        let old = textView.selectedRange().location
        textView.string = text
        // Undo steps name places in the old text. After a change from elsewhere, such as the same note in a window, they can lie past the end.
        textView.undoManager?.removeAllActions(withTarget: textView.textStorage as Any)
        textView.breakUndoCoalescing()
        textView.setSelectedRange(NSRange(location: min(isNewDocument ? cursor : old, (text as NSString).length), length: 0))
        textView.styleChecklists()
        context.coordinator.isUpdating = false
        if isNewDocument { Task { @MainActor in textView.scrollRangeToVisible(textView.selectedRange()) } }
    }

    private static func roundedFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .medium)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PlainTextEditor
        var document: Int?
        var isUpdating = false

        init(_ parent: PlainTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard !isUpdating, let textView = notification.object as? NoteTextView else { return }
            parent.text = textView.string
            textView.styleChecklists()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isUpdating, let textView = notification.object as? NSTextView else { return }
            parent.onCursorChange(textView.selectedRange().location)
        }
    }
}
