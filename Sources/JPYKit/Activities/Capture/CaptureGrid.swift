import AppKit
import SwiftUI

/// The last pictures, newest first. Click copies, dragging takes the file out.
struct CaptureGrid: View {
    let model: CaptureModel

    let columns: Int
    @FocusState private var focused: URL?

    var body: some View {
        FadingScroll(bleeds: true) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
                ForEach(model.pictures) { CaptureCard(picture: $0, model: model, focused: $focused) }
            }
            .arrowKeys(through: model.pictures.map(\.id), columns: columns, focus: $focused)
        }
        .focusSection()
    }
}

private struct CaptureCard: View {
    let picture: CapturePicture
    let model: CaptureModel
    let focused: FocusState<URL?>.Binding
    @FocusState private var isOnButton: Bool
    @State private var image: NSImage?
    @State private var isHovering = false
    @State private var hasCopied = false

    private var isActive: Bool { isHovering || isOnButton || focused.wrappedValue == picture.id }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 8, style: .continuous) }
    private var time: String {
        Calendar.current.isDateInToday(picture.date) ? picture.date.formatted(date: .omitted, time: .shortened) : picture.date.formatted(.dateTime.day().month(.abbreviated))
    }

    var body: some View {
        Button(action: copy) { thumbnail }
            .buttonStyle(BareButtonStyle())
            .focused(focused, equals: picture.id)
            .help("Click to copy, drag to take it out")
            .accessibilityLabel("Picture, \(picture.date.formatted(date: .abbreviated, time: .shortened))")
            .accessibilityHint("Copies it")
            .accessibilityAction(named: "Grab text") { model.readText(in: picture) }
            .accessibilityAction(named: "Put on the shelf") { model.sendToShelf(picture) }
            .accessibilityAction(named: "Delete") { model.remove(picture) }
            .overlay { CapturePointer(picture: picture, model: model, onClick: copy) }
            .overlay(alignment: .topTrailing) {
                IconButton(symbol: "text.viewfinder", label: "Grab text from this picture", tint: Theme.primary) { model.readText(in: picture) }
                    .focused($isOnButton)
                    .opacity(isActive && !hasCopied ? 1 : 0)
            }
            .onHover { isHovering = $0 }
            .animation(Theme.content, value: isActive)
            .task(id: picture.url) { image = await model.thumbnails.load(picture.url) }
            .task(id: hasCopied) {
                guard hasCopied else { return }
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { hasCopied = false }
            }
    }

    private var thumbnail: some View {
        Color.clear
            .frame(height: 56)
            .background(Theme.raised)
            .overlay { if let image = image ?? model.thumbnails.cached(picture.url) { Image(nsImage: image).resizable().scaledToFill() } }
            .overlay { if isActive || hasCopied { Color.black.opacity(0.55) } }
            .overlay { if hasCopied { Text("Copied").font(.islandBody) } else if isActive { Text(time).font(.islandBody) } }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
            .contentShape([.interaction, .focusEffect], shape)
    }

    private func copy() {
        hasCopied = model.copy(picture)
    }
}

/// Clear layer over a picture. SwiftUI drags cannot be limited to copying, and Finder would move the file out.
private struct CapturePointer: NSViewRepresentable {
    let picture: CapturePicture
    let model: CaptureModel
    let onClick: () -> Void

    func makeNSView(context: Context) -> PointerView { PointerView(self) }
    func updateNSView(_ view: PointerView, context: Context) { view.owner = self }

    final class PointerView: NSView, NSDraggingSource {
        var owner: CapturePointer
        private var pressed: NSEvent?

        init(_ owner: CapturePointer) {
            self.owner = owner
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { pressed = event }

        override func mouseDragged(with event: NSEvent) {
            guard let start = pressed, hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y) > 3 else { return }
            pressed = nil
            let item = NSDraggingItem(pasteboardWriter: owner.picture.url as NSURL)
            item.setDraggingFrame(bounds, contents: owner.model.thumbnails.cached(owner.picture.url))
            beginDraggingSession(with: [item], event: start, source: self)
        }

        override func mouseUp(with event: NSEvent) {
            if pressed != nil { owner.onClick() }
            pressed = nil
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

        override func menu(for event: NSEvent) -> NSMenu? {
            let (picture, model, copy) = (owner.picture, owner.model, owner.onClick)
            let menu = NSMenu()
            menu.items = [
                ActionMenuItem(title: "Copy", run: copy),
                ActionMenuItem(title: "Grab text") { model.readText(in: picture) },
                ActionMenuItem(title: "Put on the shelf") { model.sendToShelf(picture) },
                .separator(),
                ActionMenuItem(title: "Open") { NSWorkspace.shared.open(picture.url) },
                ActionMenuItem(title: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([picture.url]) },
                .separator(),
                ActionMenuItem(title: "Delete") { model.remove(picture) },
            ]
            return menu
        }
    }
}
