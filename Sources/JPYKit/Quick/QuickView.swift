import SwiftUI

/// Fills the tall panel. `paster.dismiss` closes it.
struct QuickView: View {
    @Bindable var model: QuickModel
    let paster: Paster

    init(model: QuickModel, paster: Paster) {
        self.model = model
        self.paster = paster
    }

    var body: some View {
        VStack(spacing: 10) {
            field
            if model.items.isEmpty {
                empty
            } else if let grid = model.sections.first(where: \.isGrid) {
                launcher(grid)
            } else {
                HStack(spacing: Theme.gap) {
                    results
                    if let item = model.selected {
                        Tile { QuickPreview(item: item, model: model) }.frame(width: 226)
                    }
                }
            }
            hints
        }
        .onAppear(perform: model.opened)
        .onDisappear(perform: model.closed)
        // The keyboard stays in the field, so VoiceOver would not notice what the arrows chose.
        .onChange(of: model.spokenSelection) { _, text in AccessibilityNotification.Announcement(text).post() }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            QuickSearchField(text: $model.query, placeholder: "Search apps, files, sums and more", onKey: handle)
        }
        .padding(.horizontal, Theme.margin)
        .frame(height: 44)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.tileRadius, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous).strokeBorder(Theme.rim, lineWidth: 0.5) }
    }

    @ViewBuilder
    private var empty: some View {
        if model.isLoading {
            Notice(symbol: "square.stack.3d.up.fill", title: "Finding your apps", message: "This takes a moment the first time.")
        } else {
            let reason = model.emptyReason
            Notice(symbol: "magnifyingglass", title: reason.title, message: reason.message)
        }
    }

    /// Before typing: every component, then the last things used. It fits, so nothing scrolls.
    private func launcher(_ grid: QuickSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(grid.title)
            QuickGrid(items: grid.items, selectedID: model.selectedID, run: run)
            rows(model.sections.filter { !$0.isGrid }).padding(.top, 2)
            Spacer(minLength: 0)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.islandCaption)
            .foregroundStyle(Theme.tertiary)
            .padding(.leading, 10)
            .frame(height: 22)
            .accessibilityAddTraits(.isHeader)
    }

    private func rows(_ sections: [QuickSection]) -> some View {
        let numbers = Dictionary(uniqueKeysWithValues: model.numbered.enumerated().map { ($1.id, $0 + 1) })
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(sections) { section in
                heading(section.title)
                ForEach(section.items) { item in
                    QuickRow(item: item, number: numbers[item.id], isSelected: item.id == model.selectedID) { run(item) }.id(item.id)
                }
            }
        }
    }

    private func run(_ item: QuickItem) {
        model.select(item.id)
        model.run(item, paster: paster)
    }

    private var results: some View {
        ScrollViewReader { proxy in
            FadingScroll { rows(model.sections) }
            .onChange(of: model.selectedID) { _, id in
                // The first row brings its heading back with it.
                if id == model.items.first?.id { proxy.scrollTo(id, anchor: .bottom) } else { proxy.scrollTo(id) }
            }
        }
    }

    private var pastes: Bool { model.isDemo || paster.preferences.values.pastesDirectly && Paster.canPaste }

    private var hints: some View {
        HStack(spacing: 4) {
            if let failure = model.failure {
                Text(failure).font(.islandCaption).foregroundStyle(Theme.orange).lineLimit(1)
            } else if let item = model.selected {
                KeyHint(keys: ["↩"], title: model.primaryTitle(item, pastes: pastes)) { model.run(item, paster: paster) }
                if let second = model.secondaryTitle(item, pastes: pastes) {
                    KeyHint(keys: ["⌘↩"], title: second) { model.run(item, secondary: true, paster: paster) }
                }
            }
            Spacer(minLength: 0)
            if model.items.count > 1 { KeyHint(keys: model.sections.contains(where: \.isGrid) ? ["←", "↑", "↓", "→"] : ["↑", "↓"], title: "Choose").accessibilityHidden(true) }
            KeyHint(keys: ["esc"], title: model.query.isEmpty ? "Close" : "Clear") { if !model.escape() { paster.dismiss() } }
        }
        .padding(.horizontal, 5)
        .frame(height: 24)
    }

    private func handle(_ key: QuickKey) {
        switch key {
        case .move(let direction): model.move(direction)
        case .run: if let item = model.selected { model.run(item, paster: paster) }
        case .second: if let item = model.selected { model.run(item, secondary: true, paster: paster) }
        case .number(let number):
            guard model.numbered.indices.contains(number - 1) else { return }
            model.run(model.numbered[number - 1], paster: paster)
        }
    }
}

/// Key caps with what they do. Also a button when there is something to run.
struct KeyHint: View {
    let keys: [String]
    let title: String
    var action: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        if let action {
            Button(action: action) { label }.buttonStyle(.plain).onHover { hovering = $0 }.focusable(false)
        } else { label }
    }

    private var label: some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { KeyCap($0).accessibilityHidden(true) }
            Text(title).font(.islandCaption).foregroundStyle(hovering ? Theme.primary : Theme.secondary).padding(.leading, 2)
        }
        .padding(.horizontal, 5)
        .frame(height: 24)
        .background(hovering ? Theme.raised : .clear, in: .rect(cornerRadius: 8, style: .continuous))
        .contentShape(.rect)
    }
}
