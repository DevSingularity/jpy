import SwiftUI

struct LinkEditor: View {
    let model: QuickModel
    @State var link: QuickLink
    let isNew: Bool
    @Environment(\.dismiss) private var dismiss

    private var hasClash: Bool {
        !link.keyword.isEmpty && model.links.contains { $0.id != link.id && $0.keyword.lowercased() == link.keyword.lowercased() }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $link.name, prompt: Text("Company wiki"))
                    TextField("Keyword", text: $link.keyword, prompt: Text("Optional, such as wiki"))
                    if hasClash { Text("Another link uses that keyword.").font(.callout).foregroundStyle(.orange) }
                    TextField("Address", text: $link.address, prompt: Text(verbatim: "https://wiki.example.com/search?q={query}"))
                    if !link.address.isEmpty, link.url(for: "a") == nil {
                        Text("Start with https:// or the address of another app.").font(.callout).foregroundStyle(.orange)
                    }
                    if link.opensApp { Text("This opens another app, not a website.").font(.callout).foregroundStyle(.secondary) }
                } footer: {
                    SectionNote("Put {query} where the words you type belong. Leave it out to open the same page every time.")
                }
            }
            .formStyle(.grouped)
            HStack {
                if !isNew {
                    Button("Delete", role: .destructive) {
                        model.links.removeAll { $0.id == link.id }
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    link.keyword = link.keyword.trimmingCharacters(in: .whitespaces)
                    link.address = link.address.trimmingCharacters(in: .whitespaces)
                    model.save(link)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!link.isComplete || hasClash)
            }
            .padding(16)
        }
        .frame(width: 460)
    }
}
