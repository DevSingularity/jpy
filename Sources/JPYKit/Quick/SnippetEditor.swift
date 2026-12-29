import SwiftUI

struct SnippetEditor: View {
    let model: QuickModel
    @State var snippet: Snippet
    let isNew: Bool
    @State private var confirmsDelete = false
    @Environment(\.dismiss) private var dismiss

    /// Two snippets with one keyword would make the result a coin toss.
    private var hasClash: Bool {
        !snippet.keyword.isEmpty && model.snippets.contains { $0.id != snippet.id && $0.keyword.lowercased() == snippet.keyword.lowercased() }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $snippet.name, prompt: Text("Email sign-off"))
                    TextField("Keyword", text: $snippet.keyword, prompt: Text("Optional, such as ;thanks"))
                    if hasClash { Text("Another snippet uses that keyword.").font(.callout).foregroundStyle(.orange) }
                }
                Section {
                    TextEditor(text: $snippet.text)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .frame(height: 130)
                        .accessibilityLabel("Text")
                    HStack {
                        Text("Add").foregroundStyle(.secondary)
                        ForEach(Snippet.Placeholder.allCases) { placeholder in
                            Button(placeholder.rawValue.capitalized) { snippet.text += placeholder.token }
                        }
                    }
                    .controlSize(.small)
                } header: { Text("Text") } footer: {
                    SectionNote("Date, time and clipboard are filled in when you paste.")
                }
            }
            .formStyle(.grouped)
            HStack {
                if !isNew { Button("Delete", role: .destructive) { confirmsDelete = true } }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    snippet.keyword = snippet.keyword.trimmingCharacters(in: .whitespaces)
                    model.save(snippet)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!snippet.isComplete || hasClash)
            }
            .padding(16)
        }
        .frame(width: 440)
        .confirmationDialog("Delete “\(snippet.name)”?", isPresented: $confirmsDelete) {
            Button("Delete", role: .destructive) { model.delete(snippet); dismiss() }
        } message: { Text("You cannot undo this.") }
    }
}
