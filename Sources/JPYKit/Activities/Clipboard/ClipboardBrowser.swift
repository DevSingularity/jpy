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
            search
            if !model.items.isEmpty { ClipboardPausedBanner(model: model) }
            if model.saveFailed {
                Text("New copies could not be saved. Check that this Mac has free space.")
                    .font(.islandCaption).foregroundStyle(Theme.red).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
            }
            content.frame(maxHeight: .infinity)
            ClipboardHints(model: model, item: finder.selected, perform: perform)
        }
        .onAppear { model.browserOpened() }
        .onDisappear { model.browserClosed() }
        .onChange(of: finder.selected?.id) {
            // The keyboard stays in the search field, so VoiceOver would not hear the list move.
            if let item = finder.selected { AccessibilityNotification.Announcement(item.spokenLabel).post() }
        }
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            ClipboardField(text: $finder.query, perform: perform)
            if !finder.query.isEmpty {
                IconButton(symbol: "xmark.circle.fill", label: "Clear the search") { finder.query = "" }
            }
            Segments(options: ClipboardFilter.allCases.map { ($0, $0.title) }, selection: $finder.filter, tint: Theme.cyan)
                .fixedSize()
        }
        .padding(.leading, Theme.margin)
        .padding(.trailing, 6)
        .frame(height: 44)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.tileRadius, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous).strokeBorder(Theme.rim, lineWidth: 0.5) }
    }

    @ViewBuilder
    private var content: some View {
        if model.items.isEmpty {
            ClipboardEmptyNotice(model: model)
        } else if let selected = finder.selected {
            HStack(spacing: 8) {
                list.frame(width: Self.listWidth)
                ClipboardPreview(item: selected, model: model)
            }
        } else {
            Notice(symbol: "magnifyingglass", title: "Nothing found", message: finder.query.isEmpty
                ? "There are no \(finder.filter.title.lowercased()) in your history."
                : "Try fewer letters\(finder.filter == .all ? "" : " or look in all kinds").",
                   actionTitle: finder.filter == .all ? nil : "Show all kinds") { finder.filter = .all }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            FadingScroll {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(finder.rows) { row in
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
        guard let id = finder.selected?.id else { return }
        // Going down, the row after it comes into view as well, so the selection is never in the fade.
        if isMovingDown, finder.index > 0, let place = finder.rows.firstIndex(where: { $0.id == id }), finder.rows.indices.contains(place + 1) {
            return proxy.scrollTo(finder.rows[place + 1].id)
        }
        // The first heading comes back into view with the first row.
        proxy.scrollTo(finder.index == 0 ? finder.rows.first?.id ?? id : id)
    }

    private func perform(_ command: ClipboardCommand) {
        switch command {
        case .move(let offset): finder.move(by: offset)
        case .filter(let offset): finder.stepFilter(by: offset)
        case .escape: if !finder.escape() { paster.dismiss() }
        case .undo: model.undoDelete()
        case .pick(let index):
            guard finder.results.indices.contains(index) else { return }
            finder.select(at: index)
            model.paste(finder.results[index], with: paster)
        case .use, .usePlain, .copy, .pin, .group, .delete:
            guard let item = finder.selected else { return }
            switch command {
            case .use: model.paste(item, with: paster)
            case .usePlain: model.paste(item, isShiftDown: true, with: paster)
            case .copy: model.copy(item, dismiss: paster.dismiss)
            case .pin: model.togglePin(item)
            case .group: model.stepGroup(item)
            default: model.delete(item)
            }
        }
    }
}

/// Shown keys are also buttons, so everything works with the pointer.
private struct ClipboardHints: View {
    let model: ClipboardModel
    let item: ClipboardItem?
    let perform: (ClipboardCommand) -> Void

    var body: some View {
        HStack(spacing: 2) {
            if let item {
                let verb = model.pastesDirectly ? "Paste" : "Copy"
                hint("↩", verb, .use)
                if let other = other(for: item) { hint("⇧↩", "\(verb) \(other)", .usePlain) }
                if model.pastesDirectly { hint("⌘C", "Copy", .copy) }
                hint("⌘P", item.isPinned ? "Unpin" : "Pin", .pin)
                if hasGroups, model.deleted == nil { hint("⌘G", "Group", .group) }
                hint("⌘⌫", "Delete", .delete)
            }
            Spacer(minLength: 0)
            if model.deleted != nil {
                hint("⌘Z", "Undo delete", .undo)
            } else if !hasGroups || item == nil {
                hint("⇥", "Next kind", .filter(1))
            }
        }
        .frame(height: 24)
    }

    private var hasGroups: Bool { !model.options.groups.isEmpty }

    /// What Shift changes about Return. nil when it makes no difference.
    private func other(for item: ClipboardItem) -> String? {
        switch item.kind {
        case .image: item.found?.isEmpty == false ? "its text" : nil
        case .file: "path"
        case .text where item.isRich: model.options.pastesPlain ? "styled" : "plain"
        case .text, .link, .color: nil
        }
    }

    private func hint(_ keys: String, _ title: String, _ command: ClipboardCommand) -> some View {
        Button { perform(command) } label: {
            HStack(spacing: 5) {
                KeyCap(keys)
                Text(title).font(.islandCaption)
            }
        }
        .buttonStyle(HintStyle())
        .accessibilityLabel(title)
    }
}

private struct HintStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Chrome(configuration: configuration) }

    private struct Chrome: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(hovering ? Theme.primary : Theme.secondary)
                .padding(.horizontal, 5)
                .frame(height: 24)
                .background(hovering ? Theme.raised : .clear, in: .rect(cornerRadius: 8, style: .continuous))
                .opacity(configuration.isPressed ? 0.7 : 1)
                .contentShape(.rect)
                .onHover { hovering = $0 }
        }
    }
}
