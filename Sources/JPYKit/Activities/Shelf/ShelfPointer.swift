import AppKit
import SwiftUI

/// Clear layer over a card. SwiftUI drags cannot carry several items or limit the operation to copy.
struct ShelfPointer: NSViewRepresentable {
    let id: UUID
    let model: ShelfModel

    func makeNSView(context: Context) -> PointerView { PointerView(id: id, model: model) }
    func updateNSView(_ view: PointerView, context: Context) { view.id = id }

    final class PointerView: NSView {
        var id: UUID
        private let model: ShelfModel
        private var pressed: NSEvent?

        init(id: UUID, model: ShelfModel) {
            self.id = id
            self.model = model
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            model.actions.focus()
            pressed = event
            if event.modifierFlags.contains(.command) {
                model.toggle(id)
            } else if !model.selection.contains(id) {
                model.select(id)
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start = pressed else { return }
            let distance = hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y)
            guard distance > 3 else { return }
            pressed = nil
            model.actions.beginDrag(of: id, from: self, event: start)
        }

        override func mouseUp(with event: NSEvent) {
            guard pressed != nil else { return }
            pressed = nil
            guard !event.modifierFlags.contains(.command) else { return }
            // Waiting for the release lets a press on a multi-selection start a drag of all of it.
            model.select(id)
            if event.clickCount == 2 { model.actions.openSelection() }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            model.actions.focus()
            return model.actions.menu(for: id, in: self)
        }
    }
}

/// Lies over the title. Dragging it takes everything along, a click selects everything.
struct ShelfHandle: NSViewRepresentable {
    let model: ShelfModel

    func makeNSView(context: Context) -> HandleView { HandleView(model: model) }
    func updateNSView(_ view: HandleView, context: Context) {}

    final class HandleView: NSView {
        private let model: ShelfModel
        private var pressed: NSEvent?

        init(model: ShelfModel) {
            self.model = model
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            model.actions.focus()
            pressed = event
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start = pressed, hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y) > 3 else { return }
            pressed = nil
            model.actions.beginDragOfAll(from: self, event: start)
        }

        override func mouseUp(with event: NSEvent) {
            if pressed != nil { model.toggleAll() }
            pressed = nil
        }
    }
}

/// Holds keyboard focus for the whole shelf, so it survives a card being removed.
struct ShelfKeyboard: NSViewRepresentable {
    let model: ShelfModel
    let state: NotchState

    func makeNSView(context: Context) -> KeyView {
        let view = KeyView(model: model, state: state)
        model.actions.keyboards.add(view)
        return view
    }

    func updateNSView(_ view: KeyView, context: Context) {}

    final class KeyView: NSView {
        private let model: ShelfModel
        private(set) weak var state: NotchState?

        init(model: ShelfModel, state: NotchState) {
            self.model = model
            self.state = state
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }

        override func keyDown(with event: NSEvent) {
            switch event.specialKey {
            case .delete, .deleteForward, .backspace: model.actions.removeSelection()
            case .carriageReturn, .enter: model.actions.openSelection()
            default:
                switch event.charactersIgnoringModifiers {
                case " ": model.actions.togglePreview()
                case "z" where event.modifierFlags.contains(.command): model.undoRemove()
                default: super.keyDown(with: event)
                }
            }
        }

        @objc func copy(_ sender: Any?) { model.actions.copySelection() }
        @objc func paste(_ sender: Any?) { model.paste(from: Clipboard.general) }
        override func selectAll(_ sender: Any?) { model.selectAll() }
    }
}

struct ShareAnchor: NSViewRepresentable {
    let actions: ShelfActions

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        actions.shareAnchors.add(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
