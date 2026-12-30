import AppKit
import SwiftUI

/// A form section: where notes live, and how the note of the day is named.
struct NoteFolderSettings: View {
    let model: NotesModel
    @Bindable var preferences: Preferences
    @State private var offer: Offer?
    @State private var problem: String?

    /// A folder somebody picked while there are notes that could come along.
    private struct Offer {
        let path: String?
        let notes: [(name: String?, text: String)]
        var count: String { notes.count == 1 ? "1 note" : "\(notes.count) notes" }
    }

    private var folder: String? { preferences.values.notesOptions.folder }

    var body: some View {
        Section {
            LabeledContent {
                Button("Choose…", action: choose).accessibilityLabel("Folder, choose another")
            } label: {
                Text("Folder")
                Text(folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "jpy's own").lineLimit(1).truncationMode(.middle)
            }
            if folder != nil {
                LabeledContent("Back to jpy's own folder") { Button("Use jpy's own") { ask(nil) }.accessibilityLabel("Folder, use jpy's own") }
            }
            if let problem { Caution(problem, isError: true) }
            LabeledContent {
                Button("Show in Finder", action: model.showInFinder)
            } label: {
                Text("Plain text files")
                Text(folder == nil ? "On this Mac only." : "jpy sends them nowhere. If the folder syncs, they do too.")
            }
        } header: { Text("Files") } footer: {
            SectionNote(folder == nil
                ? "Choose a folder to use notes you have, such as an Obsidian vault or one in iCloud Drive. Choosing never moves or deletes a file."
                : "jpy lists the \(NoteFolder.limit) .md and .txt files changed last, without those in folders inside. New ones are named after their first line. Deleted ones go to the Trash.")
        }
        .disabled(model.isDemo)
        .alert(offer.map { "Copy your \($0.count) to \(name($0.path))?" } ?? "", isPresented: Binding { offer != nil } set: { if !$0 { offer = nil } }, presenting: offer) { offer in
            Button("Copy") { move(offer.path, offer.notes) }
            Button("Do not copy") { move(offer.path, []) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("The ones you have stay where they are, too.") }
        Section {
            TextField("Name of today's note", text: $preferences.values.notesOptions.dailyName, prompt: Text(NoteName.daily))
        } footer: {
            SectionNote("Today: \(NoteName.daily(preferences.values.notesOptions.dailyName, on: model.isDemo ? .demoDay : .now)). Write it as in the Daily notes settings of Obsidian, with the folder in front if there is one: Daily/YYYY-MM-DD.")
        }
    }

    private func name(_ path: String?) -> String { path.map { FileManager.default.displayName(atPath: $0) } ?? "jpy's own folder" }

    private func choose() {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        panel.prompt = "Choose"
        panel.message = "Notes will live in this folder."
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { ask(url.path) }
        }
    }

    private func ask(_ path: String?) {
        problem = nil
        // jpy's own folder has names and files of its own.
        let path = path.flatMap { model.store.owns($0) ? nil : $0 }
        guard path != folder else { return }
        if let path, !FileManager.default.isWritableFile(atPath: path) { return problem = "jpy may not write in \(name(path)). Choose another folder." }
        let notes = model.present()
        if notes.isEmpty { move(path, []) } else { offer = Offer(path: path, notes: notes) }
    }

    private func move(_ path: String?, _ notes: [(name: String?, text: String)]) {
        let failures = model.move(to: path, copying: notes)
        if failures > 0 { problem = "Could not copy \(failures == 1 ? "1 note" : "\(failures) notes"). Nothing is lost, the originals are where they were." }
    }
}

private extension Date {
    /// The same picture every day.
    static let demoDay = Date(timeIntervalSinceReferenceDate: 800_000_000)
}
