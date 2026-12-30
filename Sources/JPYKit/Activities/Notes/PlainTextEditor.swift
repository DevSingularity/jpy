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
        textView.font = context.environment.letters.font(size: fontSize)
        textView.textColor = .white
        textView.setAccessibilityLabel("Note")
        scrollView.documentView = textView
        onUse(textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NoteTextView else { return }
        textView.placeholder = placeholder
        textView.setSignal(Theme.yellow, in: context.environment)
        textView.onSizeStep = onSizeStep
        textView.onFocusChange = { [weak textView, onFocusChange, onUse] focused in
            if focused, let textView { onUse(textView) }
            onFocusChange(focused)
        }
        if textView.isContinuousSpellCheckingEnabled != checksSpelling { textView.isContinuousSpellCheckingEnabled = checksSpelling }
        let font = context.environment.letters.font(size: fontSize)
        if textView.font != font {
            textView.font = font
            textView.styleChecklists()
        }

        let isNewDocument = context.coordinator.document != document
        guard isNewDocument || textView.string != text else { return }
        context.coordinator.document = document
        context.coordinator.isUpdating = true
        let old = textView.selectedRange().location, before = textView.string
        textView.string = text
        // Undo steps name places in the old text. After a change from elsewhere, such as the same note in a window, they can lie past the end.
        textView.undoManager?.removeAllActions(withTarget: textView.textStorage as Any)
        textView.breakUndoCoalescing()
        textView.setSelectedRange(NSRange(location: isNewDocument ? min(cursor, (text as NSString).length) : Self.place(of: old, in: before, after: text), length: 0))
        textView.styleChecklists()
        context.coordinator.isUpdating = false
        if isNewDocument { Task { @MainActor in textView.scrollRangeToVisible(textView.selectedRange()) } }
    }

    /// Where the cursor belongs after the text changed elsewhere. Lines added above it must not move it into another word.
    static func place(of cursor: Int, in old: String, after new: String) -> Int {
        let old = old as NSString, new = new as NSString, cursor = min(cursor, old.length), rest = old.length - cursor
        let isUntouchedBefore = cursor <= new.length && old.substring(to: cursor) == new.substring(to: cursor)
        guard !isUntouchedBefore, rest <= new.length, old.substring(from: cursor) == new.substring(from: new.length - rest) else { return min(cursor, new.length) }
        return new.length - rest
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
