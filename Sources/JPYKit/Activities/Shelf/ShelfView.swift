import QuickLook
import SwiftUI

struct ShelfView: View {
    @Bindable var model: ShelfModel
    let state: NotchState
    let size: ActivitySize

    init(model: ShelfModel, state: NotchState, size: ActivitySize) {
        self.model = model
        self.state = state
        self.size = size
    }

    var body: some View {
        Tile(padding: 0) {
            if state.isDropTarget {
                dropZone
            } else if model.items.isEmpty {
                if let undoable = model.undoable { cleared(undoable.count) } else { empty }
            } else {
                VStack(spacing: 4) {
                    header
                    grid
                }
            }
        }
        .background { ShelfKeyboard(model: model) }
        .animation(Theme.content, value: state.isDropTarget)
        .animation(Theme.content, value: model.items)
        .onAppear { model.actions.state = state }
        .quickLookPreview($model.preview, in: model.usable.compactMap { $0.file?.url })
        .onChange(of: model.preview) { _, url in
            if url == nil { model.actions.release(.preview) } else { model.actions.hold(.preview) }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Shelf").font(.islandTitle)
            Text(count).font(.islandTitle).foregroundStyle(Theme.blue).contentTransition(.numericText())
            if model.saveFailed {
                Text("Not saved").font(.islandCaption).foregroundStyle(Theme.red)
                    .help("The shelf could not be written to disk and will be lost when jpy quits.")
            }
            Spacer(minLength: 0)
            if model.undoable != nil {
                Button("Undo") { model.undoRemove() }.buttonStyle(ShelfTextButtonStyle())
            }
            HStack(spacing: 2) {
                IconButton(symbol: "plus", label: "Add files") { model.actions.addFiles() }
                IconButton(symbol: "square.and.arrow.up", label: model.selection.isEmpty ? "Share all" : "Share selection") {
                    model.actions.share()
                }
                .background { ShareAnchor(actions: model.actions) }
                IconButton(symbol: "trash", label: "Clear shelf") { model.clear() }
            }
        }
        .frame(height: 28)
        .padding(.leading, Theme.margin)
        .padding(.trailing, 8)
        .padding(.top, 8)
    }

    private var count: String {
        model.selection.isEmpty ? "\(model.items.count)" : "\(model.selection.count) of \(model.items.count)"
    }

    private var grid: some View {
        ScrollView(.vertical) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                ForEach(model.items) { ShelfCard(item: $0, model: model) }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, Theme.margin)
            .contentShape(.rect)
            .onTapGesture { model.selectNone() }
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
    }

    private var empty: some View {
        Notice(symbol: "tray.fill", title: "Nothing on the shelf",
               message: "Drag files, links or text onto the island,\nthen drag them out where you need them.",
               actionTitle: "Add files") { model.actions.addFiles() }
    }

    private func cleared(_ count: Int) -> some View {
        Notice(symbol: "trash", title: "Shelf cleared",
               message: count == 1 ? "1 item left the shelf. Files stay where they are." : "\(count) items left the shelf. Files stay where they are.",
               actionTitle: "Undo") { model.undoRemove() }
    }

    private var dropZone: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down.fill").font(.islandValue).foregroundStyle(Theme.blue)
            Text("Drop to keep it here").font(.islandTitle)
            Text("Files stay where they are").font(.islandCaption).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous).strokeBorder(Theme.blue, lineWidth: 2)
        }
    }
}

private struct ShelfTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Chrome(configuration: configuration) }

    private struct Chrome: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.islandCaption)
                .foregroundStyle(Theme.blue)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(hovering ? Theme.raisedHover : .clear, in: .capsule)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .contentShape(.capsule)
                .onHover { hovering = $0 }
        }
    }
}
