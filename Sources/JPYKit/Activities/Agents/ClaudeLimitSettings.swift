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
            if hasFailed { Text("Can’t save the script in jpy’s folder.").foregroundStyle(.red) }
            DisclosureGroup("What it does") {
                Text(verbatim: ClaudeLimitSetup.script)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
            }
        } header: {
            Text("Claude Code limits")
        } footer: {
            SectionNote("Paste the command in Terminal and run it once. Your status line stays as it is, and jpy gets the limits from Claude Code’s next answer. Undo puts back what you had.")
        }
    }

    private func copy(_ what: Copied) {
        guard let script = try? ClaudeLimitSetup.write() else { return hasFailed = true }
        hasFailed = false
        NSPasteboard.general.clearContents()
        let command = ClaudeLimitSetup.command(for: script) + (what == .undo ? ClaudeLimitSetup.undo : "")
        copied = NSPasteboard.general.setString(command, forType: .string) ? what : nil
    }
}
