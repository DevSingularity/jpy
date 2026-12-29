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
            recorder("Search", key: $preferences.values.quickShortcut, action: .quick,
                     other: ("Clipboard history", preferences.values.clipboardShortcut))
            recorder("Clipboard history", key: $preferences.values.clipboardShortcut, action: .clipboard,
                     other: ("Search", preferences.values.quickShortcut))
        } header: { Text("Shortcuts") } footer: {
            SectionNote("They work in every app. Click one, then press the new keys.")
        }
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

    private func recorder(_ title: String, key: Binding<HotKey?>, action: HotKeyCenter.Action, other: (name: String, key: HotKey?)) -> some View {
        ShortcutRecorder(title: title, key: key, others: other.key.map { [(other.name, $0)] } ?? [],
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
