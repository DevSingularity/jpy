import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct QuickSettings: View {
    @Bindable var model: QuickModel
    @State private var draft: Draft?

    @State private var linkDraft: LinkDraft?

    private struct LinkDraft: Identifiable {
        var link: QuickLink
        var isNew: Bool
        var id: UUID { link.id }
    }

    private struct Draft: Identifiable {
        var snippet: Snippet
        var isNew: Bool
        var id: UUID { snippet.id }
    }

    var body: some View {
        results
        if model.translator.isOffered { TranslationSettings(translator: model.translator, chosen: $model.options.translatesInto) }
        linkSection
        Section {
            if model.snippets.isEmpty {
                VStack(spacing: 4) {
                    Text("No snippets yet").fontWeight(.medium)
                    Text("Save text you type often, then paste it from Search.").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            ForEach(model.snippets) { snippet in
                EditableRow(name: snippet.name, detail: snippet.text.split(whereSeparator: \.isNewline).joined(separator: " "), keyword: snippet.keyword) { draft = Draft(snippet: snippet, isNew: false) }
            }
            if let failure = model.saveFailure { Caution(failure, isError: true) }
            Button("Add snippet") { draft = Draft(snippet: Snippet(), isNew: true) }
            RaycastImportButton(model: model)
        } header: { Text("Snippets") } footer: {
            SectionNote("Type a snippet's name or keyword in Search, then press Return to paste it.")
        }
        .sheet(item: $draft) { SnippetEditor(model: model, snippet: $0.snippet, isNew: $0.isNew) }
        scriptSection
    }

    private var scriptSection: some View {
        Section {
            ForEach(model.options.scriptFolders, id: \.self) { folder in
                let count = model.scripts.filter { $0.path.hasPrefix(folder + "/") }.count
                LabeledContent {
                    Button("Remove") { model.options.scriptFolders.removeAll { $0 == folder } }.accessibilityLabel("Remove \((folder as NSString).lastPathComponent)")
                } label: {
                    Text((folder as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                    Text(count == 0 ? "No script with a header" : count == 1 ? "1 script" : "\(count) scripts")
                }
            }
            Button("Add folder…", action: addFolder)
        } header: { Text("Scripts") } footer: {
            SectionNote("Search lists the scripts in these folders that start with the header Raycast uses, such as # @raycast.title. A script runs only when you choose it, and can do whatever you can do on this Mac, so add only folders you trust. The files stay as they are.")
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.allowsMultipleSelection) = (false, true, true)
        panel.prompt = "Add"
        panel.begin { response in
            guard response == .OK else { return }
            MainActor.assumeIsolated { model.options.scriptFolders += panel.urls.map(\.path).filter { !model.options.scriptFolders.contains($0) } }
        }
    }

    @ViewBuilder
    private var linkSection: some View {
        @Bindable var model = model
        Section {
            ForEach(model.links) { link in
                HStack(spacing: 10) {
                    EditableRow(name: link.name, detail: link.address, keyword: link.keyword) { linkDraft = LinkDraft(link: link, isNew: false) }
                    OrderButtons(item: link, title: link.name, list: $model.links)
                }
            }
            HStack {
                Button("Add link") { linkDraft = LinkDraft(link: QuickLink(), isNew: true) }
                Spacer()
                if model.links != QuickLink.standard { Button("Reset to defaults") { model.links = QuickLink.standard } }
            }
        } header: { Text("Links") } footer: {
            SectionNote("Type a keyword and what to look for, such as g notch. The first link that takes a query also ends every search.")
        }
        .sheet(item: $linkDraft) { LinkEditor(model: model, link: $0.link, isNew: $0.isNew) }
    }

    @ViewBuilder
    private var results: some View {
        @Bindable var model = model
        Section {
            ForEach(model.options.order) { kind in
                HStack(spacing: 10) {
                    Image(systemName: kind.symbol).foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                        Text(kind.summary).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    if model.options.keepsOrder { OrderButtons(item: kind, title: kind.title, list: $model.options.order) }
                    Toggle("Show \(kind.title.lowercased())", isOn: Binding { !model.options.hidden.contains(kind) } set: { model.options.setShown(kind, $0) })
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .disabled(model.options.shown == [kind])
                }
            }
            Picker("Order", selection: $model.options.keepsOrder) {
                Text("Best match first").tag(false)
                Text("My order").tag(true)
            }
        } header: { Text("Results") } footer: {
            SectionNote("Type : and a word for emoji and symbols, such as :heart. The ones you used last come first.")
        }
        Section {
            ForEach(model.preferences.values.searchHandles) { handle in
                HStack(spacing: 10) {
                    Text(handle.name).lineLimit(1)
                    Spacer(minLength: 12)
                    if !handle.keyword.isEmpty { Text(handle.keyword).font(.callout.monospaced()).foregroundStyle(.secondary).lineLimit(1) }
                    if let key = handle.shortcut { Text(key.label).font(.callout).foregroundStyle(.secondary) }
                    Button("Remove") { model.preferences.values.searchHandles.removeAll { $0.id == handle.id } }.accessibilityLabel("Remove the keyword and shortcut of \(handle.name)")
                }
            }
            if model.preferences.values.searchHandles.isEmpty { Text("None yet").foregroundStyle(.secondary) }
        } header: { Text("Keywords and shortcuts") } footer: {
            SectionNote("Press Command K on any result in Search, then add a keyword or record a shortcut that works in every app. Snippets and links keep their keyword below.")
        }
        Section {
            Toggle(isOn: $model.options.showsRecent) {
                Text("Recent things before you type")
                Text("Turn this off if you often share your screen.")
            }
            Toggle(isOn: $model.options.offersCopied) {
                Text("Offer what fits a copy")
                Text("For five minutes after you copy a date or an address, Search offers Calendar or Maps. It is worked out on this Mac.")
            }
            .disabled(!model.options.showsRecent)
            LabeledContent {
                Button("Forget", action: model.forgetUsage).disabled(!model.hasUsage)
            } label: {
                Text("What you use")
                Text("Search learns from what you pick. It stays on this Mac.")
            }
        } header: { Text("Habits") }
    }
}

private struct EditableRow: View {
    let name: String
    let detail: String
    let keyword: String
    let edit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).lineLimit(1)
                Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            if !keyword.isEmpty { Text(keyword).font(.callout.monospaced()).foregroundStyle(.secondary).lineLimit(1) }
            Button("Edit", action: edit).accessibilityLabel("Edit \(name)")
        }
    }
}
