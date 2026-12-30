import AppKit
import SwiftUI

/// Where a drop lands: the shelf itself, or one of the actions along the bottom.
enum ShelfDropZone: Equatable {
    case keep
    case action(ShelfDropAction)

    static let margin: CGFloat = 8
    static let gap: CGFloat = 6
    static let actionHeight: CGFloat = 44

    /// `point` is measured from the top left. Anything between zones counts as keeping.
    static func at(_ point: CGPoint, in size: CGSize, actions: [ShelfDropAction]) -> ShelfDropZone {
        guard !actions.isEmpty, point.y > size.height - margin - actionHeight else { return .keep }
        let width = (size.width - margin * 2 + gap) / CGFloat(actions.count)
        let index = Int(((point.x - margin) / width).rounded(.down))
        return actions.indices.contains(index) ? .action(actions[index]) : .keep
    }
}

/// Lies over the tile and takes drops only. Clicks go through to what is below.
struct ShelfDropTarget: NSViewRepresentable {
    let model: ShelfModel

    func makeNSView(context: Context) -> TargetView { TargetView(model: model) }
    func updateNSView(_ view: TargetView, context: Context) {}

    final class TargetView: NSView {
        private let model: ShelfModel

        init(model: ShelfModel) {
            self.model = model
            super.init(frame: .zero)
            registerForDraggedTypes([.fileURL, .URL, .string] + PasteboardPromise.types)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func update(_ sender: any NSDraggingInfo) -> NSDragOperation {
            // Items dragged out of the shelf start inside this window.
            guard sender.draggingSource == nil else { return [] }
            model.dragMoved(to: .at(convert(sender.draggingLocation, from: nil), in: bounds.size, actions: model.options.dropActions))
            return .copy
        }

        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { update(sender) }
        override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { update(sender) }
        override func draggingExited(_ sender: (any NSDraggingInfo)?) { model.dragMoved(to: nil) }
        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            let zone = model.dropZone ?? .keep
            model.dragMoved(to: nil)
            return model.accept(sender.draggingPasteboard, in: zone)
        }
    }
}

struct ShelfDropView: View {
    let actions: [ShelfDropAction]
    let zone: ShelfDropZone?

    var body: some View {
        VStack(spacing: ShelfDropZone.gap) {
            area(isActive: zone == nil || zone == .keep) {
                VStack(spacing: 4) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.islandValue)
                    Text("Drop to keep it here").font(.islandTitle)
                }
            }
            if !actions.isEmpty {
                HStack(spacing: ShelfDropZone.gap) {
                    ForEach(actions) { action in
                        area(isActive: zone == .action(action)) {
                            HStack(spacing: 6) {
                                Image(systemName: action.symbol).font(.islandTitle)
                                Text(action.title).font(.islandBody).lineLimit(1)
                            }
                        }
                    }
                }
                .frame(height: ShelfDropZone.actionHeight)
            }
        }
        .padding(ShelfDropZone.margin)
    }

    private func area(isActive: Bool, @ViewBuilder content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.tileRadius - ShelfDropZone.margin, style: .continuous)
        return content()
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(isActive ? Theme.primary : Theme.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isActive ? Theme.blue.opacity(0.24) : Theme.raised, in: shape)
            .overlay { if isActive { shape.strokeBorder(Theme.blue, lineWidth: 1.5) } }
    }
}
