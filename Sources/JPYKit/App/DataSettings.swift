import AppKit
import SwiftUI

/// A form section: where jpy keeps things, and the way out.
struct DataSettings: View {
    let services: Services
    @State private var isAsking = false

    private let folder = NoteStore.defaultDirectory

    var body: some View {
        Section {
            LabeledContent {
                Button("Show in Finder") { NSWorkspace.shared.open(folder) }
            } label: {
                Text("Where it is")
                Text(verbatim: "~/Library/Application Support/jpy")
            }
            LabeledContent {
                Button("Erase everything", role: .destructive) { isAsking = true }
            } label: {
                Text("Leaving jpy")
                Text("Erase first, then drag jpy to the Trash.")
            }
        } header: { Text("Your data") } footer: {
            SectionNote("Notes, scripts, countdowns, the shelf and the clipboard history are in that folder. Settings and focus times are with macOS, and tokens are in your Keychain.")
        }
        .disabled(services.isDemo)
        .alert("Erase everything jpy stored?", isPresented: $isAsking) {
            Button("Erase and quit", role: .destructive) { AppEraser.eraseAndQuit(services) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This erases your settings, focus times, notes, scripts, countdowns, shelf, clipboard history and connected accounts, takes jpy’s lines out of Claude Code and Codex, and stops jpy from opening at login. Files the shelf only points to, and pictures in Pictures, jpy, stay where they are. You cannot undo this.")
        }
    }
}
