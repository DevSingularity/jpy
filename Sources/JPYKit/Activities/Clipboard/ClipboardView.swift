import SwiftUI

struct ClipboardView: View {
    let model: ClipboardModel
    let state: NotchState
    let size: ActivitySize
    /// The copy that was just clicked, for a moment.
    @State private var used: String?

    init(model: ClipboardModel, state: NotchState, size: ActivitySize) {
        self.model = model
        self.state = state
        self.size = size
    }

    var body: some View {
        if model.items.isEmpty {
            Tile { ClipboardEmptyNotice(model: model) }
        } else {
            Tile(padding: 0) {
                VStack(spacing: 4) {
                    header
                    ClipboardPausedBanner(model: model, padding: Theme.margin)
                    list
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Clipboard").font(.islandTitle)
            Spacer(minLength: 0)
            if shows == .pinned || model.items.contains(where: \.isPinned) {
                Segments(options: [(.recent, "Recent"), (.pinned, "Pinned")],
                         selection: Bindable(model.preferences).values.clipboardOptions.tile, tint: Theme.cyan)
            }
            IconButton(symbol: "magnifyingglass", label: "Search the clipboard") { state.tall = .clipboard }
        }
        .frame(height: 28)
        .padding(.leading, Theme.margin)
        .padding(.trailing, 8)
        .padding(.top, 8)
    }

    private var shows: ClipboardOptions.Shows { model.options.tile }

    private var shown: [ClipboardItem] {
        shows == .recent ? Array(model.items.prefix(40)) : ClipboardSection.pinned(model.items, groups: model.options.groups).flatMap(\.items)
    }

    @ViewBuilder
    private var list: some View {
        if shown.isEmpty {
            Notice(symbol: "pin.fill", title: "Nothing pinned yet", message: "Right-click a copy to pin it.").padding(.bottom, Theme.margin)
        } else {
            rows
        }
    }

    private var rows: some View {
        FadingScroll {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: size == .full ? 2 : 1), spacing: 2) {
                ForEach(shown) { item in
                    ClipboardTileRow(item: item, model: model, state: state, isUsed: used == item.id) { use(item) }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
        }
        .task(id: used) {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { used = nil }
        }
    }

    private func use(_ item: ClipboardItem) { used = item.id }
}

private struct ClipboardTileRow: View {
    let item: ClipboardItem
    let model: ClipboardModel
    let state: NotchState
    let isUsed: Bool
    let onUse: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            ClipboardIcon(item: item, model: model, side: 20)
            Text(item.title).font(.islandBody).lineLimit(1)
            Spacer(minLength: 4)
            if isUsed {
                Text(model.pastesDirectly ? "Pasted" : "Copied").font(.islandCaption).foregroundStyle(Theme.cyan)
            } else if model.options.tile == .pinned, let group = model.groupName(of: item) {
                Text(group).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1).frame(maxWidth: 90, alignment: .trailing)
            } else {
                Text(item.shortTime).font(.islandCaption).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: model.options.rows == .compact ? 26 : 32)
        .background(hovering ? Theme.raisedHover : Color.clear, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay {
            ClipboardPointer(item: item, model: model, state: state) { (clicks: Int, window: NSWindow?) in
                guard clicks == 1 else { return }
                model.paste(item, with: paster(window))
                onUse()
            } menu: { model.menu(for: item, paster: paster($0)) }
        }
        .onHover { hovering = $0 }
        .help(item.kind == .text ? String(item.text.prefix(300)) : item.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.paste(item, with: paster(NSApp.keyWindow)); onUse() }
    }

    /// The tile stays open for the next click. Only the keyboard goes back to the app in front.
    private func paster(_ window: NSWindow?) -> Paster {
        Paster(preferences: model.preferences) {
            guard let window, window.isKeyWindow else { return }
            window.orderOut(nil)
            window.orderFrontRegardless()
        }
    }
}
