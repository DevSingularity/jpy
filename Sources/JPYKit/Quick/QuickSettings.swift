import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct QuickSettings: View {
    let model: QuickModel
    @Bindable var preferences: Preferences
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
        Section {
            recorder("Search", key: $preferences.values.quickShortcut, action: .quick, owner: .quick)
            recorder("Clipboard history", key: $preferences.values.clipboardShortcut, action: .clipboard, owner: .clipboard)
            recorder("Paste one after another", key: $preferences.values.clipboardOptions.pasteNextShortcut, action: .pasteNext, owner: .pasteNext)
        } header: { Text("Shortcuts") } footer: {
            SectionNote("They work in every app. Click one, then press the new keys. Paste one after another starts with your newest copy, and each press pastes the one before it.")
        }
        Section {
            LabeledContent("Next or previous control", value: "Tab, Shift Tab")
            LabeledContent("Move in a list, change a value", value: "Arrow keys")
            LabeledContent("Press the control", value: "Space")
            LabeledContent("One step back, then close", value: "Escape")
        } header: { Text("In the open notch") } footer: {
            if !NSApp.isFullKeyboardAccessEnabled {
                SectionNote("Tab reaches buttons once Keyboard navigation is on in System Settings, under Keyboard.")
            }
        }
        results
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
                if model.links != QuickLink.standard { Button("Use the standard set") { model.links = QuickLink.standard } }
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
