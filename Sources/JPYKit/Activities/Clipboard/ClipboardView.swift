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
                    if model.isBlocked { ClipboardAccessBanner(padding: Theme.margin) }
                    list
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Clipboard").font(.islandTitle)
            Spacer(minLength: 0)
            IconButton(symbol: "magnifyingglass", label: "Search the clipboard") { state.tall = .clipboard }
        }
        .frame(height: 28)
        .padding(.leading, Theme.margin)
        .padding(.trailing, 8)
        .padding(.top, 8)
    }

    private var list: some View {
        ScrollView(.vertical) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: size == .full ? 2 : 1), spacing: 2) {
                ForEach(model.items.prefix(40)) { item in
                    ClipboardTileRow(item: item, model: model, state: state, isUsed: used == item.id) { use(item) }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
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
            } else {
                Text(item.shortTime).font(.islandCaption).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(hovering ? Theme.raisedHover : .clear, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay {
            ClipboardPointer(item: item, model: model, state: state) { clicks, window in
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
