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

    private var fills: Binding<Bool> {
        Binding { snippet.keepsPlaceholders != true } set: { snippet.keepsPlaceholders = $0 ? nil : true }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $snippet.name, prompt: Text("Email sign-off"))
                    TextField("Keyword", text: $snippet.keyword, prompt: Text("Optional, such as ;thanks"))
                    if hasClash { Caution("Another snippet uses that keyword.") }
                }
                Section {
                    TextEditor(text: $snippet.text)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .frame(height: 130)
                        .accessibilityLabel("Text")
                    HStack {
                        Text("Add").foregroundStyle(.secondary)
                        ForEach(Snippet.parts, id: \.0) { name, part in
                            Button(name) { snippet.text += part }
                                .disabled(snippet.keepsPlaceholders == true)
                        }
                    }
                    .controlSize(.small)
                    if snippet.keepsPlaceholders == true || Snippet.hasPlaceholder(snippet.text) {
                        Toggle("Fill in what stands in braces", isOn: fills)
                    }
                } header: { Text("Text") } footer: {
                    SectionNote(snippet.keepsPlaceholders == true ? "Pasted exactly as written." : "Filled in when you paste. Search asks for each blank first, and the caret ends up at the cursor. Dates can shift and have a format of their own: {date offset=\"+2d\" format=\"yyyy-MM-dd\"}.")
                }
            }
            .formStyle(.grouped)
            .keepsDraft(of: $snippet, isNew: isNew, in: model.snippetDrafts) { $0.name.isEmpty ? $0.text : $0.name }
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
