import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct QuickSettings: View {
    let model: QuickModel
    @Bindable var preferences: Preferences
    @State private var draft: Draft?

    private struct Draft: Identifiable {
        var snippet: Snippet
        var isNew: Bool
        var id: UUID { snippet.id }
    }

    var body: some View {
        Section {
            recorder("Search", key: $preferences.values.quickShortcut, action: .quick, owner: .quick)
            recorder("Clipboard history", key: $preferences.values.clipboardShortcut, action: .clipboard, owner: .clipboard)
        } header: { Text("Shortcuts") } footer: {
            SectionNote("They work in every app. Click one, then press the new keys.")
        }
        results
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
                SnippetRow(snippet: snippet) { draft = Draft(snippet: snippet, isNew: false) }
            }
            if let failure = model.snippetFailure { Text(failure).font(.callout).foregroundStyle(.red) }
            Button("Add snippet") { draft = Draft(snippet: Snippet(), isNew: true) }
        } header: { Text("Snippets") } footer: {
            SectionNote("Type a snippet's name or keyword in Search, then press Return to paste it.")
        }
        .sheet(item: $draft) { SnippetEditor(model: model, snippet: $0.snippet, isNew: $0.isNew) }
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
        } header: { Text("Results") }
        Section {
            Toggle(isOn: $model.options.showsRecent) {
                Text("Recent things before you type")
                Text("Turn this off if you often share your screen.")
            }
            LabeledContent {
                Button("Forget", action: model.forgetUsage).disabled(!model.hasUsage)
            } label: {
                Text("What you use")
                Text("Search learns from what you pick. It stays on this Mac.")
            }
        } header: { Text("Habits") }
    }

    private func recorder(_ title: String, key: Binding<HotKey?>, action: HotKeyCenter.Action, owner: ShortcutOwner) -> some View {
        ShortcutRecorder(title: title, key: key, others: preferences.values.namedShortcuts(except: owner),
                         isUnavailable: model.unavailableShortcuts.contains(action), pause: model.pauseShortcuts)
    }
}

private struct SnippetRow: View {
    let snippet: Snippet
    let edit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(snippet.name).lineLimit(1)
                Text(snippet.text.split(whereSeparator: \.isNewline).joined(separator: " ")).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            if !snippet.keyword.isEmpty { Text(snippet.keyword).font(.callout.monospaced()).foregroundStyle(.secondary).lineLimit(1) }
            Button("Edit", action: edit).accessibilityLabel("Edit \(snippet.name)")
        }
    }
}
