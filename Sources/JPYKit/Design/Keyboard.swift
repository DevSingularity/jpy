import AppKit
import SwiftUI

/// Where an arrow key goes in a list or grid that reads row by row.
enum ArrowStep {
    /// nil when the key means nothing here. The ends hold, so a held key stops there.
    static func index(from index: Int, by key: KeyEquivalent, count: Int, columns: Int = 1, isRightToLeft: Bool = false) -> Int? {
        let step: Int
        switch key {
        case .upArrow: step = -columns
        case .downArrow: step = columns
        case .leftArrow where columns > 1: step = isRightToLeft ? 1 : -1
        case .rightArrow where columns > 1: step = isRightToLeft ? -1 : 1
        default: return nil
        }
        let next = index + step
        return (0..<count).contains(next) ? next : index
    }
}

private struct ArrowKeys<ID: Hashable>: ViewModifier {
    let ids: [ID]
    let columns: Int
    let focus: FocusState<ID?>.Binding
    let remove: ((ID) -> Void)?
    @Environment(\.layoutDirection) private var direction

    /// The key itself sends 7F, which SwiftUI does not call `delete`.
    private static var deletes: [KeyEquivalent] { [.delete, .deleteForward, KeyEquivalent("\u{7F}")] }

    func body(content: Content) -> some View {
        // Read here, not in the closure, or SwiftUI does not follow it.
        let focused = focus.wrappedValue
        return content.onKeyPress(phases: [.down, .repeat]) { press in
            guard press.modifiers.isDisjoint(with: [.command, .option, .control, .shift]),
                  let id = focused, let index = ids.firstIndex(of: id) else { return .ignored }
            if let remove, Self.deletes.contains(press.key) {
                focus.wrappedValue = ids.dropFirst(index + 1).first ?? ids.prefix(index).last
                remove(id)
                return .handled
            }
            guard let next = ArrowStep.index(from: index, by: press.key, count: ids.count, columns: columns, isRightToLeft: direction == .rightToLeft) else { return .ignored }
            focus.wrappedValue = ids[next]
            return .handled
        }
    }
}

extension View {
    /// Arrow keys walk rows that carry `.focused(focus, equals: id)`. Delete takes the row out where that can be undone.
    func arrowKeys<ID: Hashable>(through ids: [ID], columns: Int = 1, focus: FocusState<ID?>.Binding, remove: ((ID) -> Void)? = nil) -> some View {
        modifier(ArrowKeys(ids: ids, columns: columns, focus: focus, remove: remove))
    }
}

/// Keeps Tab inside one tile before it goes to the next, and starts in the first one instead of the header.
struct TileFocus: ViewModifier {
    let isFirst: Bool
    @FocusState private var isInside: Bool

    func body(content: Content) -> some View {
        content
            .focusSection()
            .focused($isInside)
            .onAppear { if isFirst, Self.keyboardOpenedIt { isInside = true } }
    }

    /// The panel often opens without the keyboard. Taking the focus then would take it from the app in front.
    private static var keyboardOpenedIt: Bool {
        if let type = NSApp.currentEvent?.type, [.leftMouseDown, .leftMouseUp, .rightMouseUp, .scrollWheel].contains(type) { return false }
        return NSApp.windows.contains { $0.isKeyWindow && $0.styleMask.contains(.nonactivatingPanel) }
    }
}

/// Lets a menu open below its button, so it is in the same place for the pointer and the keyboard.
@MainActor
final class MenuAnchor {
    fileprivate(set) weak var view: NSView?

    func open(_ menu: NSMenu, holding state: NotchState) {
        guard let view else { return }
        state.holds += 1
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -6), in: view)
        state.holds -= 1
    }
}

struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}
