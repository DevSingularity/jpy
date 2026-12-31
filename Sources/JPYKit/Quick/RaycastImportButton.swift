import SwiftUI

/// Picks a file, shows what is in it, and adds it only after a click.
struct RaycastImportButton: View {
    let model: QuickModel
    @State private var found: RaycastImport?
    @State private var failure: String?

    var body: some View {
        LabeledContent {
            Button("Choose file…", action: choose)
        } label: {
            Text("Import from Raycast")
            Text("In Raycast, run Export Snippets or Export Quicklinks, then choose the file here.")
        }
        .sheet(item: $found) { RaycastImportSheet(model: model, found: $0) }
        if let failure { Caution(failure, isError: true) }
    }

    private func choose() {
        failure = nil
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .init(filenameExtension: "rayconfig")].compactMap { $0 }
        panel.prompt = "Look inside"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { read(url) }
        }
    }

    private func read(_ url: URL) {
        let snippets = model.snippets, links = model.links
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try RaycastImport(RaycastImport.read(url), snippets: snippets, links: links) }
            }.value
            switch result {
            case .success(let content): found = content
            case .failure(let error): failure = error.localizedDescription
            }
        }
    }
}

struct RaycastImportSheet: View {
    let model: QuickModel
    let found: RaycastImport
    @Environment(\.dismiss) private var dismiss

    private var hasNew: Bool { !found.snippets.isEmpty || !found.links.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    if found.foundSnippets > 0 { row("Snippets", found.snippets.count, of: found.foundSnippets) }
                    if found.foundLinks > 0 { row("Links", found.links.count, of: found.foundLinks) }
                    if found.foundSnippets + found.foundLinks == 0 { Text("This file is empty.") }
                } header: { Text("Found in the file") } footer: {
                    if !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(notes, id: \.self) { Text($0) }
                        }
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                if hasNew {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Add \(found.snippets.count + found.links.count)") {
                        model.add(found)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ title: String, _ new: Int, of all: Int) -> some View {
        LabeledContent(title) { Text(new == all ? "\(all) new" : "\(new) new of \(all)").monospacedDigit() }
    }

    private var notes: [String] {
        var notes: [String] = []
        func note(_ count: Int, _ one: String, _ many: String) { if count > 0 { notes.append(count == 1 ? "1 \(one)" : "\(count) \(many)") } }
        note(found.known, "is already here and is skipped.", "are already here and are skipped.")
        note(found.empty, "has no name or content and is skipped.", "have no name or content and are skipped.")
        if !found.unusable.isEmpty {
            let names = found.unusable.prefix(3).map { $0.count > 30 ? $0.prefix(29) + "…" : $0 }
            let more = found.unusable.count - names.count
            notes.append("Left out, because jpy cannot open these or fill in their blanks: \(names.joined(separator: ", "))\(more > 0 ? " and \(more) more" : "").")
        }
        note(found.takenKeywords, "snippet comes without its keyword, which another one uses.", "snippets come without their keyword, which another one uses.")
        note(found.unfilled, "snippet has a placeholder jpy does not fill in. It stays as text.", "snippets have a placeholder jpy does not fill in. It stays as text.")
        return notes
    }
}
