import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct NotesSettings: View {
    let model: NotesModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            Picker("Text size", selection: $preferences.values.notesOptions.textSize) {
                Text("Standard").tag(NotesOptions.TextSize.standard)
                Text("Large").tag(NotesOptions.TextSize.large)
                Text("Larger").tag(NotesOptions.TextSize.larger)
            }
            Picker("Count", selection: $preferences.values.notesOptions.counter) {
                Text("Words").tag(NotesOptions.Counter.words)
                Text("Characters").tag(NotesOptions.Counter.characters)
                Text("Nothing").tag(NotesOptions.Counter.nothing)
            }
            Toggle("Check spelling", isOn: $preferences.values.notesOptions.checksSpelling)
        } header: { Text("Writing") } footer: {
            SectionNote("Command plus and minus change the text size while you write. End a line with = to see the answer to a sum, and press Return or Tab to keep it.")
        }
        Section {
            LabeledContent {
                Button("Show in Finder", action: model.showInFinder)
            } label: {
                Text("\(model.notes.count) \(model.notes.count == 1 ? "note" : "notes")")
                Text("Plain text files. jpy never uploads them.")
            }
        } header: { Text("Files") }
    }
}
