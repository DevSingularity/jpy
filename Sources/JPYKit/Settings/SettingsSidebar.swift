import SwiftUI

/// Search on top, then either the sections or what was found.
struct SettingsSidebar: View {
    let services: Services
    let navigation: SettingsNavigation
    @Binding var query: String
    @State private var chosen: SettingsHit.ID?
    @FocusState private var isSearching: Bool

    private var hits: [SettingsHit] { SettingsIndex.hits(for: query) }
    private var isFinding: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        Group {
            if isFinding { results } else { sections }
        }
        .safeAreaInset(edge: .top, spacing: 0) { field }
        .onChange(of: query) { chosen = nil }
    }

    private var field: some View {
        SearchBox(query: $query) {
            TextField("Search settings", text: $query)
                .accessibilityLabel("Search settings")
                .focused($isSearching)
                .onSubmit { if let hit = hits.first(where: { $0.id == chosen }) ?? hits.first { open(hit) } }
                .onKeyPress(.downArrow) { step(1) }
                .onKeyPress(.upArrow) { step(-1) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            Button("Search settings") { isSearching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true)
        }
    }

    // MARK: Sections

    private var selection: Binding<SettingsSection?> {
        Binding { navigation.section } set: { if let section = $0 { navigation.section = section } }
    }

    private var sections: some View {
        List(selection: selection) {
            ForEach(SettingsSection.main, content: row)
            ForEach(ActivityID.Category.allCases) { category in
                let activities = components.filter { $0.category == category }
                if !activities.isEmpty {
                    Section(category.rawValue) { ForEach(activities.map(SettingsSection.component), content: row) }
                }
            }
        }
    }

    /// Components in use, plus the one being looked at from the library.
    private var components: [ActivityID] {
        let running = services.preferences.values.running
        return ActivityID.library.filter { running.contains($0) || navigation.section == .component($0) }
    }

    private func row(_ item: SettingsSection) -> some View {
        Label { Text(item.title).lineLimit(1) } icon: { SettingsIcon(item) }.tag(item).help(item.title)
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        if hits.isEmpty {
            ContentUnavailableView("Nothing found", systemImage: "magnifyingglass", description: Text("Try another word, such as sound or colour."))
        } else {
            List(selection: Binding { chosen } set: { id in hits.first { $0.id == id }.map(open) }) {
                ForEach(hits) { hit in
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(hit.title).lineLimit(2)
                            if hit.row != nil { Text(hit.section.title).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        }
                    } icon: { SettingsIcon(hit.section) }
                    .padding(.vertical, 2)
                    .tag(hit.id)
                }
            }
        }
    }

    private func open(_ hit: SettingsHit) {
        chosen = hit.id
        navigation.open(hit)
    }

    private func step(_ offset: Int) -> KeyPress.Result {
        let hits = hits
        guard !hits.isEmpty else { return .ignored }
        let index = hits.firstIndex { $0.id == chosen }.map { min(max($0 + offset, 0), hits.count - 1) } ?? 0
        open(hits[index])
        return .handled
    }
}

/// Around a text field that finds things. Escape empties it.
struct SearchBox<Field: View>: View {
    @Binding var query: String
    @ViewBuilder let field: Field

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            field.textFieldStyle(.plain).onExitCommand { query = "" }
            if !query.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.quaternary.opacity(0.7), in: .rect(cornerRadius: 7, style: .continuous))
    }
}
