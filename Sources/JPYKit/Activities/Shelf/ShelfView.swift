import QuickLook
import SwiftUI

struct ShelfView: View {
    @Bindable var model: ShelfModel
    @State private var isOverTitle = false
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile(padding: 0) {
            if isDropping {
                ShelfDropView(actions: model.options.dropActions, zone: model.dropZone)
            } else if model.items.isEmpty, model.downloads.coming.isEmpty, !model.smaller.isWorking, model.outcome == nil {
                if model.arriving > 0 {
                    Notice(symbol: "tray.and.arrow.down.fill", title: "Adding to the shelf")
                } else if let undoable = model.undoable { cleared(undoable.count) } else if model.downloads.isRefused { refused } else {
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
        .animation(Theme.content, value: model.downloads.coming.map(\.id))
        .animation(Theme.content, value: model.smaller.jobs.map(\.id))
        .animation(Theme.content, value: model.outcome)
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
            if model.items.isEmpty { Text("Shelf").font(.islandTitle).padding(.leading, 8) } else { title }
            if model.saveFailed {
                problem("Not saved")
                    .help("The shelf could not be written to disk and will be lost when jpy quits.")
            }
            if model.arriving > 0 {
                Text("Adding \(model.arriving)").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
            } else if let notice = model.notice {
                if !notice.isProblem {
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
                pasteButton
                IconButton(symbol: "plus", label: "Add files") { model.actions.addFiles() }
                Group {
                    IconButton(symbol: "square.and.arrow.up", label: model.selection.isEmpty ? "Share all" : "Share selection") {
                        model.actions.share()
                    }
                    .background { ShareAnchor(actions: model.actions) }
                    IconButton(symbol: "trash", label: "Clear shelf") { model.clear() }
                }
                .disabled(model.items.isEmpty)
            }
        }
        .frame(height: 28)
        .padding(.leading, Theme.margin - 8)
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

    /// Also the handle for everything on the shelf.
    private var title: some View {
        let takes = model.selection.isEmpty ? "everything" : "the selection"
        return HStack(spacing: 6) {
            Text("Shelf").foregroundStyle(Theme.primary)
            Text(count).foregroundStyle(Theme.blue).contentTransition(.numericText())
            Image(systemName: "square.stack.3d.up.fill").imageScale(.small).foregroundStyle(isOverTitle ? Theme.primary : Theme.tertiary)
        }
        .font(.islandTitle)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(isOverTitle ? Theme.raisedHover : .clear, in: .capsule)
        .overlay { ShelfHandle(model: model) }
        .onHover { isOverTitle = $0 }
        .help("Drag to take \(takes) with you. Click to select everything.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shelf, \(count)")
        .accessibilityHint("Selects everything")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.toggleAll() }
    }

    private var pasteButton: some View {
        IconButton(symbol: "doc.on.clipboard", label: "Paste") { model.paste(from: Clipboard.general) }
    }

    private var count: String {
        model.selection.isEmpty ? "\(model.items.count)" : "\(model.selection.count) of \(model.items.count)"
    }

    private var grid: some View {
        ScrollViewReader { proxy in FadingScroll {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: ShelfGrid.smallest), spacing: ShelfGrid.gap)], spacing: ShelfGrid.gap) {
                if model.downloads.isRefused { DownloadsOffCard() }
                if let outcome = model.outcome { ComingCard(outcome) { model.dismissOutcome() } }
                ForEach(model.smaller.jobs) { job in ComingCard(job) { model.smaller.cancel(job.id) } }
                ForEach(model.downloads.coming) { download in ComingCard(download) { model.downloads.cancel(download.id) } }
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
               message: model.notice?.text ?? "Drag files, links or text onto the notch,\nthen drag them out where you need them.",
               actionTitle: "Add files", action: { model.actions.addFiles() }, other: ("Paste", { model.paste(from: Clipboard.general) }))
    }

    @Environment(\.openURL) private var openURL

    private var refused: some View {
        Notice(symbol: "lock.fill", title: "Downloads cannot be shown", message: "Allow jpy to see the Downloads folder\nin Privacy & Security, Files & Folders.",
               actionTitle: "Open System Settings", action: { openURL(DownloadsOffCard.page) },
               other: ("Turn off", { model.preferences.values.shelfOptions.showsDownloads = false }))
    }

    private func cleared(_ count: Int) -> some View {
        Notice(symbol: "trash", title: "Shelf cleared",
               message: (count == 1 ? "1 item left the shelf. " : "\(count) items left the shelf. ")
                   + (model.undoSavesFiles ? "Copies kept only here\nare deleted when this closes." : "Files stay where they are."),
               actionTitle: "Undo") { model.undoRemove() }
    }
}
