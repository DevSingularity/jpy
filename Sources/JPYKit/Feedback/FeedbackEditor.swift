import AppKit
import SwiftUI

/// A plain field that hands pasted pictures and files on instead of ignoring them.
struct FeedbackEditor: NSViewRepresentable {
    @Binding var text: String
    let label: String
    let pasteMedia: () -> Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        (scroll.drawsBackground, scroll.hasVerticalScroller, scroll.autohidesScrollers) = (false, true, true)
        let view = FeedbackTextView(frame: .zero)
        view.delegate = context.coordinator
        (view.isRichText, view.allowsUndo, view.drawsBackground) = (false, true, false)
        view.font = .systemFont(ofSize: 14)
        view.textColor = .labelColor
        view.textContainerInset = NSSize(width: 6, height: 8)
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? FeedbackTextView else { return }
        context.coordinator.text = $text
        view.pasteMedia = pasteMedia
        view.setAccessibilityLabel(label)
        if view.string != text { view.string = text }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>?

        func textDidChange(_ notification: Notification) { (notification.object as? NSTextView).map { text?.wrappedValue = $0.string } }
    }
}

final class FeedbackTextView: NSTextView {
    var pasteMedia: () -> Bool = { false }

    override func paste(_ sender: Any?) {
        if !pasteMedia() { super.paste(sender) }
    }

    /// A plain field turns Paste off when there is only a picture to paste.
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(paste(_:)) ? isEditable : super.validateUserInterfaceItem(item)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    /// Dropped files belong to the panel. This field would write their paths.
    override func updateDragTypeRegistration() { unregisterDraggedTypes() }

    /// Tab goes on to the next control, as in every form.
    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(sender) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(sender) }
}
