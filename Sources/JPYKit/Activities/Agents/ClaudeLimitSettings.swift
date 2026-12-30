import AppKit
import SwiftUI

struct ClaudeLimitSettings: View {
    private struct Copied: Hashable {
        var account: AgentSource
        var isUndo: Bool
    }

    let options: AgentsOptions
    @State private var copied: Copied?
    @State private var hasFailed = false

    var body: some View {
        Section {
            let accounts = options.sources(of: .claude)
            // Not over the accounts themselves: with the same rows in two lists, a form puts what follows them in the wrong section.
            ForEach(accounts.map { Copied(account: $0, isUndo: false) }, id: \.self) { setUp in
                let undo = Copied(account: setUp.account, isUndo: true)
                LabeledContent(accounts.count == 1 ? "Set up in Terminal" : "Set up \(options.title(of: setUp.account)) in Terminal") {
                    HStack(spacing: 8) {
                        Button(copied == undo ? "Copied" : "Copy undo") { copy(undo) }
                        Button(copied == setUp ? "Copied" : "Copy command") { copy(setUp) }.buttonStyle(.borderedProminent)
                    }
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
        guard let script = try? ClaudeLimitSetup.write(), let command = ClaudeLimitSetup.command(for: script, account: what.account.folder) else { return hasFailed = true }
        hasFailed = false
        copied = Clipboard.write { $0.setString(command + (what.isUndo ? ClaudeLimitSetup.undo : ""), forType: .string) } ? what : nil
    }
}
