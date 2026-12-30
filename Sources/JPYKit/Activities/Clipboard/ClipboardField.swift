import AppKit
import SwiftUI

/// One line that has focus from the first frame and passes list keys on.
struct ClipboardField: NSViewRepresentable {
    @Binding var text: String
    var prompt = "Search the clipboard"
    let perform: (ClipboardCommand) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> KeyField {
        let field = KeyField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.font = context.environment.letters.font(size: 17)
        field.textColor = .white
        // VoiceOver reads the cell, not the field.
        field.cell?.setAccessibilityLabel(prompt)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: KeyField, context: Context) {
        context.coordinator.parent = self
        field.perform = perform
        let alignment: NSTextAlignment = context.environment.layoutDirection == .rightToLeft ? .right : .left
        if field.alignment != alignment || field.placeholderAttributedString == nil {
            field.alignment = alignment
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            field.placeholderAttributedString = NSAttributedString(string: prompt, attributes: [
                .font: context.environment.letters.font(size: 17), .foregroundColor: Strength.tertiary.nsColor, .paragraphStyle: paragraph,
            ])
        }
        if field.stringValue != text { field.stringValue = text }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ClipboardField
        init(_ parent: ClipboardField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let isShiftDown = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
            guard let command = ClipboardCommand(selector: selector, isShiftDown: isShiftDown) else { return false }
            parent.perform(command)
            return true
        }
    }

    final class KeyField: NSTextField {
        var perform: (ClipboardCommand) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Opened from a tile, the panel does not have the keyboard yet.
            if let window, window.canBecomeKey, window.isVisible { window.makeKey() }
            window?.makeFirstResponder(self)
        }

        /// Runs before the Edit menu, which would otherwise take Command C and Command Z.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard event.type == .keyDown,
                  let command = ClipboardCommand(shortcut: event.charactersIgnoringModifiers, keyCode: event.keyCode, modifiers: event.modifierFlags)
            else { return super.performKeyEquivalent(with: event) }
            perform(command)
            return true
        }
    }
}
