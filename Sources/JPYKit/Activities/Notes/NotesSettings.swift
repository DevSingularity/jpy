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
        } footer: {
            SectionNote("Command plus and minus change the size too. Type - [ ] and a space for a checklist, or = after a sum for its answer.")
        }
        NoteFolderSettings(model: model, preferences: preferences)
    }
}
