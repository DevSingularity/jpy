import AppKit
import SwiftUI

/// A form section: where jpy keeps things, and the way out.
struct DataSettings: View {
    let services: Services
    @State private var isAsking = false
    @State private var usesLimitScript = false

    private let folder = NoteStore.defaultDirectory

    var body: some View {
        Section {
            LabeledContent {
                Button("Show in Finder") { NSWorkspace.shared.open(folder) }
            } label: {
                Text("Your data")
                Text(verbatim: "~/Library/Application Support/jpy")
            }
            LabeledContent {
                Button("Erase everything", role: .destructive) {
                    usesLimitScript = ClaudeLimitSetup.isInUse(by: services.preferences.values.agentsOptions)
                    isAsking = true
                }
            } label: {
                Text("Leaving jpy")
                Text("Erase first, then drag jpy to the Trash.")
            }
        } header: {
            Text("Stored on this Mac")
        } footer: {
            SectionNote("The folder holds notes, scripts, countdowns, the shelf and copies. macOS keeps settings and focus times, your Keychain keeps tokens.")
        }
        .disabled(services.isDemo)
        .alert("Erase everything jpy stored?", isPresented: $isAsking) {
            Button("Erase and quit", role: .destructive) { AppEraser.eraseAndQuit(services) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.eraseWarning(usesLimitScript: usesLimitScript))
        }
    }

    static func eraseWarning(usesLimitScript: Bool) -> String {
        (usesLimitScript ? "Claude Code's status line still runs jpy's script. Cancel, choose Copy undo in the Agents settings and run it first, because the undo is erased too.\n\n" : "") + "This erases your settings, focus times, notes, scripts, countdowns, shelf, clipboard history, captured pictures, feedback drafts, connected accounts and the backups jpy made before restoring. It also stops jpy from opening at login and takes jpy’s lines for live sessions out of Claude Code and Codex. Files the shelf only points to, what the shelf saved in Pictures, jpy, pictures Capture saved in a folder, and notes in a folder you chose stay where they are. You cannot undo this."
    }
}
