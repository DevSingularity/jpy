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
            if isDropping {
                ShelfDropView(actions: model.options.dropActions, zone: model.dropZone)
            } else if model.items.isEmpty {
                if model.arriving > 0 {
                    Notice(symbol: "tray.and.arrow.down.fill", title: "Adding to the shelf")
                } else if let undoable = model.undoable { cleared(undoable.count) } else {
                    empty
                }
            } else {
                VStack(spacing: 4) {
                    header
                    grid
                }
            }
        }
        .background { ShelfKeyboard(model: model, state: state) }
        .overlay { ShelfDropTarget(model: model) }
        .animation(Theme.content, value: isDropping)
        .animation(Theme.content, value: model.items)
        .onAppear { model.actions.state = state }
        .quickLookPreview($model.preview, in: model.usable.compactMap { $0.file?.url })
        .onChange(of: model.preview) { _, url in
            if url == nil { model.actions.release(.preview) } else { model.actions.hold(.preview) }
        }
    }

    /// The island reports drags anywhere on it, the tile reports the ones right above it.
    private var isDropping: Bool { state.isDropTarget || model.dropZone != nil }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Shelf").font(.islandTitle)
            Text(count).font(.islandTitle).foregroundStyle(Theme.blue).contentTransition(.numericText())
            if model.saveFailed {
                problem("Not saved")
                    .help("The shelf could not be written to disk and will be lost when jpy quits.")
            }
            if model.arriving > 0 {
                Text("Adding \(model.arriving)").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
            } else if let notice = model.notice {
                if notice == .copiedPath {
                    Text(notice.text).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
                } else {
                    problem(notice.text)
                }
            }
            Spacer(minLength: 0)
            if model.undoable != nil {
                UndoButton(help: "Put back what you removed") { model.undoRemove() }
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

    private func problem(_ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
            Text(text).lineLimit(1)
        }
        .font(.islandCaption)
        .foregroundStyle(Theme.red)
    }

    private var count: String {
        model.selection.isEmpty ? "\(model.items.count)" : "\(model.selection.count) of \(model.items.count)"
    }

    private var grid: some View {
        ScrollViewReader { proxy in FadingScroll {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: ShelfGrid.smallest), spacing: ShelfGrid.gap)], spacing: ShelfGrid.gap) {
                ForEach(model.items) { ShelfCard(item: $0, model: model) }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, Theme.margin)
            .contentShape(.rect)
            .onTapGesture { model.selectNone() }
        }
        .onChange(of: model.selected?.id) { if let id = model.selected?.id { proxy.scrollTo(id) } } }
    }

    private var empty: some View {
        Notice(symbol: "tray.fill", title: "Nothing on the shelf",
               message: "Drag files, links or text onto the island,\nthen drag them out where you need them.",
               actionTitle: "Add files") { model.actions.addFiles() }
    }

    private func cleared(_ count: Int) -> some View {
        Notice(symbol: "trash", title: "Shelf cleared",
               message: (count == 1 ? "1 item left the shelf. " : "\(count) items left the shelf. ")
                   + (model.undoSavesFiles ? "Copies kept only here\nare deleted when this closes." : "Files stay where they are."),
               actionTitle: "Undo") { model.undoRemove() }
    }
}
