import AppKit
import SwiftUI

enum ClipboardCommand: Equatable {
    case move(Int), use, usePlain, copy, pin, group, delete, undo, pick(Int), filter(Int), escape

    /// The top-row digits, which sit in the same place on every layout.
    private static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    init?(shortcut characters: String?, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        guard modifiers.intersection([.command, .shift, .option, .control]) == .command else { return nil }
        if let index = Self.digits.firstIndex(of: keyCode) {
            self = .pick(index)
        } else if keyCode == 51 {
            self = .delete
        } else {
            switch characters?.lowercased() {
            case "c": self = .copy
            case "p": self = .pin
            case "g": self = .group
            case "z": self = .undo
            default: return nil
            }
        }
    }

    /// Text system commands, so an input method finishes composing before Return or the arrows act on the list.
    init?(selector: Selector, isShiftDown: Bool) {
        switch selector {
        case #selector(NSResponder.moveUp(_:)): self = .move(-1)
        case #selector(NSResponder.moveDown(_:)): self = .move(1)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): self = .move(-6)
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): self = .move(6)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)): self = isShiftDown ? .usePlain : .use
        case #selector(NSResponder.insertTab(_:)): self = .filter(1)
        case #selector(NSResponder.insertBacktab(_:)): self = .filter(-1)
        case #selector(NSResponder.cancelOperation(_:)): self = .escape
        default: return nil
        }
    }
}

/// Search field that has focus from the first frame and passes list keys on.
struct ClipboardField: NSViewRepresentable {
    @Binding var text: String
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
        let base = NSFont.systemFont(ofSize: 17, weight: .medium)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 17) } ?? base
        field.font = font
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(string: "Search the clipboard", attributes: [
            .font: font, .foregroundColor: NSColor(Theme.tertiary),
        ])
        field.setAccessibilityLabel("Search the clipboard")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: KeyField, context: Context) {
        context.coordinator.parent = self
        field.perform = perform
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
