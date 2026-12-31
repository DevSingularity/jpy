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
                    if hasClash { Caution("Another link uses that keyword.") }
                    TextField("Address", text: $link.address, prompt: Text(verbatim: "https://wiki.example.com/search?q={query}"))
                    if !link.address.isEmpty, link.url(for: "a") == nil {
                        Caution("Start with https://, a folder such as ~/Projects, or the address of another app.")
                    }
                    if link.opensApp { Text("This opens another app, not a website.").font(.callout).foregroundStyle(.secondary) }
                    Picker("Open with", selection: $link.app) {
                        Text(link.isFile ? "Finder, or the usual app" : "The usual app").tag(String?.none)
                        // One that is not on this Mac stays chosen.
                        ForEach(link.app.map { app in model.appNames.contains(app) ? [] : [app] } ?? [], id: \.self) { Text($0).tag(Optional($0)) }
                        ForEach(model.appNames, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                } footer: {
                    SectionNote("Put {query} where the words you type belong. For more than one blank give each a name: https://github.com/{argument name=\"owner\"}/{argument name=\"repository\"}. Search then asks for one after the other.")
                }
            }
            .formStyle(.grouped)
            .keepsDraft(of: $link, isNew: isNew, in: model.linkDrafts) { $0.name.isEmpty ? $0.address : $0.name }
            HStack {
                if !isNew {
                    Button("Delete", role: .destructive) {
                        model.links.removeAll { $0.id == link.id }
                        model.linkDrafts?.discard(link.id)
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
