import AppKit
import SwiftUI

struct ClaudeLimitSettings: View {
    private enum Copied { case setUp, undo }

    @State private var copied: Copied?
    @State private var hasFailed = false

    var body: some View {
        Section {
            LabeledContent("Set up in Terminal") {
                HStack(spacing: 8) {
                    Button(copied == .undo ? "Copied" : "Copy undo") { copy(.undo) }
                    Button(copied == .setUp ? "Copied" : "Copy command") { copy(.setUp) }.buttonStyle(.borderedProminent)
                }
            }
            if hasFailed { Caution("Could not save the script in jpy's folder.", isError: true) }
            DisclosureGroup("What it does") {
                Text(verbatim: ClaudeLimitSetup.script)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
            }
        } header: {
            Text("Claude Code limits")
        } footer: {
            SectionNote("Run the command once in Terminal. Your status line keeps working, and the limits come with the next answer. Undo puts back what you had.")
        }
    }

    private func copy(_ what: Copied) {
        guard let script = try? ClaudeLimitSetup.write() else { return hasFailed = true }
        hasFailed = false
        let command = ClaudeLimitSetup.command(for: script) + (what == .undo ? ClaudeLimitSetup.undo : "")
        copied = Clipboard.write { $0.setString(command, forType: .string) } ? what : nil
    }
}
