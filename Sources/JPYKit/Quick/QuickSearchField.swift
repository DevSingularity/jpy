import AppKit
import SwiftUI

enum QuickKey: Equatable {
    case move(QuickMove), next, previous, run, second, look, copyPath, actions, number(Int)
}

/// An AppKit field, so arrows and Return reach Search while an input method is composing nothing.
struct QuickSearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var label = "Search"
    /// Shows dots. Decided when the field is made.
    var isSecret = false
    let onKey: (QuickKey) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field: NSTextField = isSecret ? SecretField() : Field()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .white
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        (field as? Field)?.onKey = onKey
        (field as? SecretField)?.onKey = onKey
        let alignment: NSTextAlignment = context.environment.layoutDirection == .rightToLeft ? .right : .left
        let font = context.environment.letters.font(size: 17)
        if field.alignment != alignment || field.font != font || field.placeholderAttributedString?.string != placeholder {
            // VoiceOver reads the cell, not the field.
            field.cell?.setAccessibilityLabel(label)
            field.alignment = alignment
            field.font = font
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
                .font: font, .foregroundColor: Strength.tertiary.nsColor, .paragraphStyle: paragraph,
            ])
        }
        if field.stringValue != text { field.stringValue = text }
    }

    final class Field: NSTextField {
        var onKey: (QuickKey) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }

        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            Self.prepare(currentEditor())
            return accepted
        }

        fileprivate static func prepare(_ editor: NSText?) {
            if let editor = editor as? NSTextView {
                editor.insertionPointColor = .white
                editor.selectedTextAttributes = [.backgroundColor: NSColor.white.withAlphaComponent(0.24)]
                editor.isContinuousSpellCheckingEnabled = false
                // The pointer is often resting where the panel opens, so start with the caret at the end.
                editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            }
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard currentEditor() != nil, let key = Self.key(for: event) else { return super.performKeyEquivalent(with: event) }
            if !event.isARepeat { onKey(key) }
            return true
        }

        static func key(for event: NSEvent) -> QuickKey? {
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift]), letter = event.charactersIgnoringModifiers?.lowercased()
            // The keys Finder uses.
            if modifiers == [.command, .option], letter == "c" { return .copyPath }
            guard modifiers == .command else { return nil }
            if letter == "y" { return .look }
            if letter == "k" { return .actions }
            if event.keyCode == 36 || event.keyCode == 76 { return .second }
            guard let digit = event.charactersIgnoringModifiers.flatMap({ Int($0) }), (1...9).contains(digit) else { return nil }
            return .number(digit)
        }
    }

    /// The same for a password. AppKit shows dots and keeps it out of undo and dictation.
    final class SecretField: NSSecureTextField {
        var onKey: (QuickKey) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }

        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            Field.prepare(currentEditor())
            return accepted
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard currentEditor() != nil, let key = Field.key(for: event) else { return super.performKeyEquivalent(with: event) }
            if !event.isARepeat { onKey(key) }
            return true
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: QuickSearchField

        init(_ parent: QuickSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertBacktab(_:)): parent.onKey(.previous)
            case #selector(NSResponder.insertTab(_:)): parent.onKey(.next)
            case #selector(NSResponder.moveUp(_:)): parent.onKey(.move(.up))
            case #selector(NSResponder.moveDown(_:)): parent.onKey(.move(.down))
            // With text in the field these move the caret.
            case #selector(NSResponder.moveLeft(_:)) where textView.string.isEmpty: parent.onKey(.move(.left))
            case #selector(NSResponder.moveRight(_:)) where textView.string.isEmpty: parent.onKey(.move(.right))
            case #selector(NSResponder.insertNewline(_:)):
                // Held down, it would answer its own question.
                if NSApp.currentEvent.map({ $0.type == .keyDown && $0.isARepeat }) != true { parent.onKey(.run) }
            default: return false
            }
            return true
        }
    }
}
