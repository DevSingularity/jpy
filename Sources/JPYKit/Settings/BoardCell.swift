import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A choice in the menu of something on the board.
struct BoardChoice: Identifiable {
    enum Kind {
        case run(@MainActor () -> Void)
        case more([BoardChoice])
        case line
    }

    let id = UUID()
    var title = ""
    var symbol: String?
    var kind = Kind.line
    var isOn = true

    static func action(_ title: String, _ symbol: String? = nil, isOn: Bool = true, _ run: @escaping @MainActor () -> Void) -> Self {
        Self(title: title, symbol: symbol, kind: .run(run), isOn: isOn)
    }

    static func more(_ title: String, _ symbol: String? = nil, _ choices: [BoardChoice]) -> Self {
        Self(title: title, symbol: symbol, kind: .more(choices), isOn: !choices.isEmpty)
    }

    static var line: Self { Self() }
}

@MainActor
final class BoardMenu: NSMenu {
    convenience init(_ choices: [BoardChoice]) {
        self.init(title: "")
        autoenablesItems = false
        for choice in choices {
            if case .line = choice.kind { addItem(.separator()); continue }
            let item = NSMenuItem(title: choice.title, action: nil, keyEquivalent: "")
            item.image = choice.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
            item.isEnabled = choice.isOn
            switch choice.kind {
            case .more(let choices): item.submenu = BoardMenu(choices)
            case .run(let run):
                item.representedObject = run
                item.target = self
                item.action = #selector(choose)
            case .line: break
            }
            addItem(item)
        }
    }

    @objc private func choose(_ item: NSMenuItem) { (item.representedObject as? @MainActor () -> Void)?() }
}

/// Drag it, or press it for the same moves in a menu. The keyboard and VoiceOver get that menu too.
struct BoardCell<Content: View>: View {
    let label: String
    /// nil for empty places, which can be filled but not dragged.
    var item: BoardItem?
    var radius: CGFloat = 8
    let choices: () -> [BoardChoice]
    let pickUp: (BoardItem) -> Void
    var remove: (() -> Void)?
    /// Under the pointer or with the focus, and not any more.
    var onPoint: (Bool) -> Void = { _ in }
    @ViewBuilder let content: Content

    @State private var anchor = MenuAnchor()
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        draggable
            .onHover { isHovering = $0 }
            .focusable(interactions: .edit)
            .focused($isFocused)
            .focusEffectDisabled()
            .onChange(of: isHovering || isFocused) { onPoint($1) }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(isFocused ? Color.accentColor : .gray.opacity(isHovering ? 0.6 : 0), lineWidth: isFocused ? 2.5 : 1)
                    .allowsHitTesting(false)
            }
            .onKeyPress(keys: [.return, .space, .downArrow]) { _ in show(); return .handled }
            .onDeleteCommand(perform: remove)
            .help(label)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityHint("Opens a menu with places and changes.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, show)
            .accessibilityAction(.showMenu, show)
    }

    @ViewBuilder
    private var draggable: some View {
        let cell = content
            .contentShape(.rect(cornerRadius: radius))
            .background { MenuAnchorView(anchor: anchor) }
            .onTapGesture(perform: show)
        if let item {
            cell.onDrag { pickUp(item); return BoardDrag.provider() }
        } else {
            cell
        }
    }

    /// After the current event, because the menu keeps its own event loop until it closes.
    private func show() {
        let menu = BoardMenu(choices())
        DispatchQueue.main.async { [anchor] in
            guard let view = anchor.view, view.window != nil else { return }
            menu.popUp(positioning: nil, at: CGPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view)
        }
    }
}

@MainActor
private final class MenuAnchor {
    weak var view: NSView?
}

private struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.setAccessibilityElement(false)
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

/// Says only that something of the board is on its way. What it is stays in the view, so nothing else can be dropped here.
enum BoardDrag {
    static let type = UTType(filenameExtension: "jpyboard", conformingTo: .data) ?? .data

    static func provider() -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { done in
            done(Data([1]), nil)
            return nil
        }
        return provider
    }
}

struct BoardDrop: DropDelegate {
    let item: BoardItem?
    @Binding var target: BoardSpot?
    let accepts: (BoardItem, BoardSpot) -> Bool
    let drop: (BoardItem, BoardSpot) -> Void
    let spot: (CGPoint) -> BoardSpot

    func validateDrop(info: DropInfo) -> Bool { item != nil && info.hasItemsConforming(to: [BoardDrag.type]) }
    func dropEntered(info: DropInfo) { aim(info) }
    func dropExited(info: DropInfo) { target = nil }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: aim(info) ? .move : .forbidden) }

    func performDrop(info: DropInfo) -> Bool {
        defer { target = nil }
        guard let item, aim(info) else { return false }
        drop(item, spot(info.location))
        return true
    }

    @discardableResult
    private func aim(_ info: DropInfo) -> Bool {
        let place = spot(info.location)
        let fits = item.map { accepts($0, place) } ?? false
        if target != (fits ? place : nil) { target = fits ? place : nil }
        return fits
    }
}
