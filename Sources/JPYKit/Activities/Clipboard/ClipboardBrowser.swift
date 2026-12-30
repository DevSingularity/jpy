import SwiftUI

/// Searchable history in the tall panel, driven by the keyboard.
struct ClipboardBrowser: View {
    let model: ClipboardModel
    let paster: Paster

    private static let listWidth: CGFloat = 272
    @Bindable private var finder: ClipboardFinder

    init(model: ClipboardModel, paster: Paster) {
        self.model = model
        self.paster = paster
        finder = model.finder
    }

    var body: some View {
        VStack(spacing: 8) {
            top
            if !model.items.isEmpty { ClipboardPausedBanner(model: model) }
            if model.offersPasting, !model.items.isEmpty { ClipboardPasteOffer(model: model, dismiss: paster.dismiss) }
            if model.saveFailed {
                Text("New copies could not be saved. Check that this Mac has free space.")
                    .font(.islandCaption).foregroundStyle(Theme.red).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
            }
            content.filled()
            ClipboardHints(model: model, perform: perform)
        }
        .filled()
        .onAppear { model.browserOpened() }
        .onDisappear { model.browserClosed() }
        .onChange(of: finder.selected?.id) {
            // The keyboard stays in the search field, so VoiceOver would not hear the list move.
            if let item = finder.selected { AccessibilityNotification.Announcement(item.spokenLabel).post() }
        }
        .onChange(of: finder.chosenIDs.count) { _, count in
            if count > 0 { AccessibilityNotification.Announcement(count == 1 ? "1 copy chosen" : "\(count) copies chosen").post() }
        }
        .onChange(of: model.message) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
    }

    private var top: some View {
        HStack(spacing: 10) {
            switch finder.pane {
            case .preview, .actions, .forms: search
            case .edit:
                symbol("pencil")
                Text("Edit, then \(model.verbs.use.lowercased())").font(.islandTitle)
                Spacer(minLength: 0)
                Text("The original stays in your history").font(.islandCaption).foregroundStyle(Theme.secondary).padding(.trailing, 8)
            case .name:
                symbol("tag.fill")
                nameField("Name this copy")
                if finder.subject?.name != nil {
                    Text("Leave it empty to remove the name").font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize().padding(.trailing, 8)
                }
            case .snippet:
                symbol("text.quote")
                nameField("Name this snippet")
                Text("Find it by this name in Search").font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize().padding(.trailing, 8)
            }
        }
        .padding(.leading, Theme.margin)
        .padding(.trailing, 6)
        .frame(height: 44)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.tileRadius, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous).strokeBorder(Theme.rim, lineWidth: 0.5) }
    }

    private func nameField(_ words: String) -> some View {
        ClipboardField(text: $finder.draft, label: words, perform: perform).prompt(words, isShown: finder.draft.isEmpty)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
    }

    @ViewBuilder
    private var search: some View {
        symbol("magnifyingglass")
        ClipboardField(text: $finder.query, perform: perform).prompt("Search the clipboard", isShown: finder.query.isEmpty)
        if !finder.query.isEmpty {
            IconButton(symbol: "xmark.circle.fill", label: "Clear the search") { finder.query = "" }
        }
        Segments(options: ClipboardFilter.allCases.map { ($0, $0.title) }, selection: $finder.filter, tint: Theme.cyan)
            .fixedSize()
    }

    @ViewBuilder
    private var content: some View {
        if finder.pane == .edit {
            Tile(padding: 0) { ClipboardEditor(text: $finder.draft, perform: perform) }
        } else if model.items.isEmpty {
            ClipboardEmptyNotice(model: model)
        } else if let selected = finder.selected ?? finder.slots.lazy.compactMap(\.item).first {
            HStack(spacing: 8) {
                list.frame(width: Self.listWidth)
                Group {
                    if finder.pane == .actions, let item = finder.subject {
                        ClipboardActionList(item: item, model: model, paster: paster)
                    } else if finder.pane == .forms {
                        ClipboardFormList(model: model, paster: paster)
                    } else if !finder.chosenIDs.isEmpty {
                        ClipboardChosen(items: finder.chosen, model: model)
                    } else {
                        ClipboardPreview(item: finder.subject ?? selected, model: model)
                    }
                }
                .filled()
            }
            // Kept for when something is found again.
            .unseen(finder.selected == nil)
            .overlay { if finder.selected == nil { nothing } }
        } else { nothing }
    }

    private var nothing: some View {
        Notice(symbol: "magnifyingglass", title: "Nothing found", message: finder.query.isEmpty
            ? "There are no \(finder.filter.title.lowercased()) in your history."
            : "Try fewer letters\(finder.filter == .all ? "" : " or look in all kinds").",
               actionTitle: finder.filter == .all ? nil : "Show all kinds") { finder.filter = .all }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            FadingScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // Named by place, so a keystroke fills the rows that are there. Making new ones takes longer than a frame.
                    ForEach(finder.slots.indices, id: \.self) { place in
                        let row = finder.slots[place]
                        Group {
                            switch row {
                            case .header(let title, _):
                                Text(title).font(.islandCaption).foregroundStyle(Theme.secondary)
                                    .padding(.leading, 10).frame(height: 24)
                                    .accessibilityAddTraits(.isHeader)
                            case .item(let item, let index):
                                ClipboardRow(item: item, index: index, isSelected: index == finder.index, model: model, paster: paster)
                                    .onAppear { if row == finder.rows.last { finder.showMore() } }
                            }
                        }
                        .unseen(place >= finder.rows.count)
                    }
                }
            }
            .onAppear { reveal(in: proxy, isMovingDown: true) }
            .onChange(of: Shown(id: finder.selected?.id, index: finder.index)) { old, new in
                reveal(in: proxy, isMovingDown: new.index > old.index)
            }
        }
    }

    private struct Shown: Equatable {
        let id: String?
        let index: Int
    }

    private func reveal(in proxy: ScrollViewProxy, isMovingDown: Bool) {
        guard let id = finder.selected?.id, let place = finder.rows.firstIndex(where: { $0.id == id }) else { return }
        // Going down, the row after it comes into view as well, so the selection is never in the fade.
        if isMovingDown, finder.index > 0, finder.rows.indices.contains(place + 1) { return proxy.scrollTo(place + 1) }
        // The first heading comes back into view with the first row.
        proxy.scrollTo(finder.index == 0 ? 0 : place)
    }

    private func perform(_ command: ClipboardCommand) { model.perform(command, with: paster) }
}
