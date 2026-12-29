import AppKit
import SwiftUI

/// Vertical scroll and drag move the script, a click plays or pauses it.
struct ScriptPointer: NSViewRepresentable {
    /// Points the text should follow, down is positive.
    let onMove: (CGFloat) -> Void
    let onClick: () -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }

    func updateNSView(_ view: Catcher, context: Context) {
        view.onMove = onMove
        view.onClick = onClick
    }

    final class Catcher: NSView {
        var onMove: (CGFloat) -> Void = { _ in }
        var onClick: () -> Void = {}
        private var travelled: CGFloat = 0

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func isAccessibilityElement() -> Bool { false }

        override func scrollWheel(with event: NSEvent) {
            guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return }
            onMove(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12))
        }

        override func mouseDown(with event: NSEvent) { travelled = 0 }

        override func mouseDragged(with event: NSEvent) {
            travelled += abs(event.deltaY) + abs(event.deltaX)
            onMove(event.deltaY)
        }

        override func mouseUp(with event: NSEvent) {
            if travelled < 3 { onClick() }
        }
    }
}
