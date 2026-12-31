import SwiftUI
import UniformTypeIdentifiers

/// A form section: one file to keep, or to take to another Mac.
struct BackupSettings: View {
    let services: Services
    @State private var made: BackupDocument?
    @State private var isOpening = false
    @State private var opened: AppBackup?
    @State private var problem: String?
    @State private var isSaved = false

    var body: some View {
        Section {
            LabeledContent {
                Button("Save a backup…", action: make)
            } label: {
                Text("Back up")
                Text(isSaved ? "Saved." : "Settings, notes, scripts, countdowns, snippets and focus times, in one file.")
            }
            LabeledContent {
                Button("Open a backup…") { isOpening = true }
            } label: {
                Text("Restore")
                Text("On a new Mac, this brings everything in the file over.")
            }
        } header: {
            Text("Back up and move")
        } footer: {
            SectionNote("Copies, the shelf and connected accounts are not in the file. Anyone who has it can read your notes.\(services.preferences.values.notesOptions.folder == nil ? "" : " Notes in the folder you chose are not in it.")")
        }
        .disabled(services.isDemo)
        .fileExporter(isPresented: isPresent($made), document: made, contentType: AppBackup.type, defaultFilename: made?.fileName) { result in
            switch result {
            case .success:
                isSaved = true
                AccessibilityNotification.Announcement("Backup saved.").post()
            case .failure(let error): problem = error.localizedDescription
            }
        }
        // Two importers or exporters on one view cancel each other out.
        .background {
            Color.clear.fileImporter(isPresented: $isOpening, allowedContentTypes: [AppBackup.type]) { result in
                switch result {
                case .success(let url): open(url)
                case .failure(let error): problem = error.localizedDescription
                }
            }
        }
        .alert("Replace what jpy has with this backup?", isPresented: isPresent($opened), presenting: opened) { backup in
            Button("Restore and quit", role: .destructive) { restore(backup) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(Self.warning(for: $0)) }
        .alert("The backup did not work", isPresented: isPresent($problem), presenting: problem) { _ in } message: { Text($0) }
    }

    static func warning(for backup: AppBackup) -> String {
        let notes = backup.noteCount == 0 ? "no notes" : backup.noteCount == 1 ? "1 note" : "\(backup.noteCount) notes"
        return "It is from \(backup.made.formatted(date: .long, time: .shortened)) and has \(notes).\n\nYour settings, notes, scripts, countdowns, snippets and focus times on this Mac are replaced. jpy keeps them in its folder as a backup first.\n\nA backup can hold commands that jpy runs, so open only your own. jpy quits. Open it again afterwards."
    }

    private func make() {
        isSaved = false
        do { made = try BackupDocument(AppBackup.current(services)) } catch { problem = message(error) }
    }

    private func message(_ error: any Error) -> String { (error as? AppBackup.Failure)?.message ?? error.localizedDescription }

    private func open(_ url: URL) {
        do throws(AppBackup.Failure) { opened = try AppBackup(contentsOf: url) } catch { problem = error.message }
    }

    private func restore(_ backup: AppBackup) {
        do { try backup.restoreAndQuit(services) } catch {
            problem = (error as? AppBackup.Failure)?.message ?? "\(error.localizedDescription) Your things are as they were."
        }
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }
}

@MainActor extension AppBackup {
    /// With what was typed a moment ago.
    static func current(_ services: Services) throws(Failure) -> AppBackup {
        try saveEverything(services)
        return try AppBackup(folder: NoteStore.defaultDirectory, defaults: .standard)
    }

    /// Runs in one go on the main thread and leaves without the usual goodbye, so no model can save over the restored files.
    func restoreAndQuit(_ services: Services) throws -> Never {
        try Self.saveEverything(services)
        services.clipboard.finish()
        try restore(to: NoteStore.defaultDirectory, defaults: .standard)
        UserDefaults.standard.synchronize()
        exit(0)
    }

    private static func saveEverything(_ services: Services) throws(Failure) {
        services.preferences.flush()
        services.notes.flush()
        services.prompter.archive.flush()
        guard services.notes.saveError == nil, services.prompter.archive.saveFailure == nil else { throw .unsaved }
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes = [AppBackup.type]
    let data: Data
    let fileName: String

    init(_ backup: AppBackup) throws {
        data = try backup.data
        fileName = "jpy \(backup.made.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()))"
    }

    init(configuration: ReadConfiguration) throws { try self.init(AppBackup(configuration.file.regularFileContents ?? Data())) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
