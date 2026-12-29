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
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            QuickSearchField(text: $model.query, placeholder: "Search apps, sums and snippets", onKey: handle)
        }
        .padding(.horizontal, Theme.margin)
        .frame(height: 46)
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

    private var results: some View {
        let numbers = Dictionary(uniqueKeysWithValues: model.items.prefix(9).enumerated().map { ($1.id, $0 + 1) })
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.sections) { section in
                        Text(section.title)
                            .font(.islandCaption)
                            .foregroundStyle(Theme.tertiary)
                            .padding(.leading, 10)
                            .frame(height: 22)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(section.items) { item in
                            QuickRow(item: item, number: numbers[item.id], isSelected: item.id == model.selectedID) {
                                model.select(item.id)
                                model.run(item, paster: paster)
                            }
                            .id(item.id)
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .onChange(of: model.selectedID) { _, id in
                // The first row brings its heading back with it.
                if id == model.items.first?.id { proxy.scrollTo(id, anchor: .bottom) } else { proxy.scrollTo(id) }
            }
        }
    }

    private var pastes: Bool { model.isDemo || paster.preferences.values.pastesDirectly && Paster.canPaste }

    private var hints: some View {
        HStack(spacing: 14) {
            if let failure = model.failure {
                Text(failure).font(.islandCaption).foregroundStyle(Theme.orange).lineLimit(1)
            } else if let item = model.selected {
                KeyHint(keys: ["return"], title: item.primaryTitle(pastes: pastes)) { model.run(item, paster: paster) }
                if let second = item.secondaryTitle(pastes: pastes) {
                    KeyHint(keys: ["command", "return"], title: second) { model.run(item, secondary: true, paster: paster) }
                }
            }
            Spacer(minLength: 0)
            if model.items.count > 1 { KeyHint(keys: ["arrow.up", "arrow.down"], title: "Choose") }
            KeyHint(keys: ["escape"], title: model.query.isEmpty ? "Close" : "Clear") { if !model.escape() { paster.dismiss() } }
        }
        .padding(.horizontal, 10)
        .frame(height: 22)
    }

    private func handle(_ key: QuickKey) {
        switch key {
        case .up: model.move(by: -1)
        case .down: model.move(by: 1)
        case .run: if let item = model.selected { model.run(item, paster: paster) }
        case .second: if let item = model.selected { model.run(item, secondary: true, paster: paster) }
        case .number(let number):
            guard model.items.indices.contains(number - 1) else { return }
            model.run(model.items[number - 1], paster: paster)
        }
    }
}

/// Key caps with what they do. Also a button when there is something to run.
private struct KeyHint: View {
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
            ForEach(keys, id: \.self) { key in
                cap(key)
                    .foregroundStyle(hovering ? Theme.primary : Theme.secondary)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(hovering ? Theme.raisedHover : Theme.raised, in: .rect(cornerRadius: 6, style: .continuous))
                    .accessibilityHidden(true)
            }
            Text(title).font(.islandCaption).foregroundStyle(hovering ? Theme.primary : Theme.secondary).padding(.leading, 3)
        }
        .contentShape(.rect)
    }

    /// The escape symbol is hard to recognise, so that key shows its name.
    @ViewBuilder
    private func cap(_ key: String) -> some View {
        if key == "escape" {
            Text("esc").font(.islandCaption).padding(.horizontal, 5)
        } else {
            Image(systemName: key).font(.system(size: 11, weight: .semibold))
        }
    }
}
