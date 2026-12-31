import QuickLook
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
            content.filled()
            hints
        }
        .filled()
        .onAppear(perform: model.opened)
        .onDisappear(perform: model.closed)
        .quickLookPreview($model.preview)
        .translates()
        // The keyboard stays in the field, so VoiceOver would not notice what the arrows chose.
        .onChange(of: model.spoken(pastes: pastes)) { _, text in AccessibilityNotification.Announcement(text).post() }
    }

    @ViewBuilder
    private var content: some View {
        if let filling = model.filling {
            QuickFillingView(filling: filling, model: model, paster: paster)
        } else if model.pane != .preview {
            besideItem
        } else if model.items.isEmpty {
            empty
        } else if let grid = model.sections.first(where: \.isGrid) {
            launcher(grid)
        } else {
            HStack(spacing: Theme.gap) {
                results
                if let item = model.selected {
                    Tile { QuickPreview(item: item, model: model) }.filled().frame(width: 226)
                }
            }
        }
    }

    /// The result stays in sight while something is chosen for it.
    private var besideItem: some View {
        HStack(spacing: Theme.gap) {
            switch model.pane {
            case .preview: EmptyView()
            case .actions(let item, let place):
                Tile { QuickPreview(item: item, model: model) }.filled()
                QuickActionList(item: item, place: place, model: model, paster: paster).frame(width: 330)
            case .recording(let item, let action):
                Tile { QuickPreview(item: item, model: model) }.filled()
                QuickRecorder(item: item, action: action, model: model).frame(width: 330)
            case .output(let item, let line): QuickOutput(item: item, line: line, output: model.output)
            }
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: model.filling == nil ? "magnifyingglass" : "pencil").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            let title = model.filling?.blank.title
            let words = title.map { "\($0)\(model.filling?.blank.usual.map { $0.isEmpty ? "" : ", or \($0)" } ?? "")" } ?? "Search apps, files, sums and more"
            QuickSearchField(text: $model.typed, placeholder: words, label: title ?? "Search", isSecret: model.filling?.blank.isSecret == true, onKey: handle)
                .id(model.filling?.blank.isSecret == true)
                .prompt(words, isShown: model.typed.isEmpty)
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
        let lines = Line.list(sections)
        // Named by place, so a keystroke fills the rows that are there. Making new ones takes longer than a frame.
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { place in
                switch lines[place] {
                case .heading(let title): heading(title)
                case .item(let item, let number):
                    QuickRow(item: item, number: number <= 9 ? number : nil, isSelected: item.id == model.selectedID, title: model.rowTitle(item), detail: model.detail(of: item)) { run(item) }
                }
            }
        }
    }

    private enum Line {
        case heading(String)
        case item(QuickItem, number: Int)

        static func list(_ sections: [QuickSection]) -> [Line] {
            var number = 0
            return sections.flatMap { section in
                [.heading(section.title)] + section.items.map { number += 1; return .item($0, number: number) }
            }
        }

        func isItem(_ id: String?) -> Bool {
            if case .item(let item, _) = self { item.id == id } else { false }
        }
    }

    private func run(_ item: QuickItem) { model.click(item, paster: paster) }

    private var results: some View {
        ScrollViewReader { proxy in
            FadingScroll { rows(model.sections) }
            .onChange(of: model.selectedID) { _, id in
                // The first row brings its heading back with it.
                guard let place = Line.list(model.sections).firstIndex(where: { $0.isItem(id) }) else { return }
                proxy.scrollTo(place == 1 ? 0 : place)
            }
        }
    }

    private var pastes: Bool { model.isDemo || paster.pastes }

    private var hints: some View {
        HStack(spacing: 4) {
            if let failure = model.failure {
                Text(failure).font(.islandCaption).foregroundStyle(Theme.orange).lineLimit(1)
            } else if let filling = model.filling {
                KeyHint(keys: ["↩"], title: filling.isKeyword ? "Save" : filling.isLast ? model.primaryTitle(filling.item, pastes: pastes) : "Next") { model.fill(paster: paster) }
                if filling.isLast, !filling.isKeyword, let second = model.secondaryTitle(filling.item, pastes: pastes) {
                    KeyHint(keys: ["⌘↩"], title: second) { model.fill(secondary: true, paster: paster) }
                }
                if filling.index > 0 { KeyHint(keys: ["⇧⇥"], title: "Previous") { model.previousBlank() } }
            } else if model.pane != .preview {
                if case .actions = model.pane {
                    KeyHint(keys: ["↩"], title: "Choose") { model.runAction(paster: paster) }
                } else if case .output(_, let line) = model.pane, model.output != nil {
                    KeyHint(keys: ["⌘↩"], title: "Copy") { model.copyOutput(paster) }
                    if model.output.map({ $0.text.count { $0.isNewline } > 13 }) == true { KeyHint(keys: ["↓"], title: "More") { model.scrollOutput(from: line, by: 8) } }
                }
            } else if let item = model.selected {
                if item.isUsable { KeyHint(keys: ["↩"], title: model.primaryTitle(item, pastes: pastes)) { model.run(item, paster: paster) } }
                if let second = model.secondaryTitle(item, pastes: pastes) {
                    KeyHint(keys: ["⌘↩"], title: second) { model.run(item, secondary: true, paster: paster) }
                }
                if let file = item.file { KeyHint(keys: ["⌘Y"], title: "Quick Look") { model.look(at: file) } }
                if model.hasMoreActions(item) { KeyHint(keys: ["⌘K"], title: "Actions", action: model.toggleActions) }
            }
            Spacer(minLength: 0)
            if model.filling == nil ? model.pane == .preview && model.items.count > 1 : model.filling?.blank.choices.isEmpty == false { KeyHint(keys: model.filling == nil && model.sections.contains(where: \.isGrid) ? ["↑↓←→"] : ["↑↓"], title: "Choose").accessibilityHidden(true) }
            KeyHint(keys: ["esc"], title: model.isRunningScript ? "Stop" : model.filling != nil || model.pane != .preview ? "Back" : model.query.isEmpty ? "Close" : "Clear") { if !model.escape() { paster.dismiss() } }
        }
        .padding(.horizontal, 5)
        .frame(height: 24)
    }

    private func handle(_ key: QuickKey) {
        if model.filling != nil {
            switch key {
            case .move(.up): model.moveInFilling(by: -1)
            case .move(.down): model.moveInFilling(by: 1)
            case .previous: model.previousBlank()
            // Return after the last one, so Tab never pastes by accident.
            case .next: if model.filling?.isLast == false { model.fill(paster: paster) }
            case .run: model.fill(paster: paster)
            case .second: model.fill(secondary: true, paster: paster)
            default: break
            }
            return
        }
        if case .output(_, let line) = model.pane {
            switch key {
            case .move(.up), .previous: model.scrollOutput(from: line, by: -8)
            case .move(.down), .next: model.scrollOutput(from: line, by: 8)
            case .second: model.copyOutput(paster)
            default: break
            }
            return
        }
        if case .actions = model.pane {
            switch key {
            case .move(.up), .previous: return model.moveInActions(by: -1, pastes: pastes)
            case .move(.down), .next: return model.moveInActions(by: 1, pastes: pastes)
            case .run: return model.runAction(paster: paster)
            case .actions: return model.toggleActions()
            case .move, .number: return
            case .second, .look, .copyPath: model.pane = .preview
            }
        }
        switch key {
        case .actions: model.toggleActions()
        case .move(let direction): model.move(direction)
        case .next: model.move(.down)
        case .previous: model.move(.up)
        case .run: if let item = model.selected { model.run(item, paster: paster) }
        case .second: if let item = model.selected { model.run(item, secondary: true, paster: paster) }
        case .look: if let file = model.selected?.file { model.look(at: file) }
        case .copyPath: if let item = model.selected { model.copyPath(item, paster: paster) }
        case .number(let number):
            guard model.numbered.indices.contains(number - 1) else { return }
            model.click(model.numbered[number - 1], paster: paster)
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
