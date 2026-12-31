import AppKit
import SwiftUI

/// Where Codex and Claude Code keep their sessions, for people who moved the folder or have more than one account.
struct AgentFolders: View {
    @Binding var options: AgentsOptions
    let remove: (AgentSource) -> Void

    var body: some View {
        Section {
            ForEach(options.accounts) { account in
                let sessions = AgentPaths.standard[account.source], path = sessions.deletingLastPathComponent().path, place = (path as NSString).abbreviatingWithTildeInPath
                let hasSessions = FileManager.default.fileExists(atPath: sessions.path)
                LabeledContent {
                    Button("Remove") { remove(account.source) }
                        .accessibilityLabel("Remove \(options.title(of: account.source))")
                } label: {
                    TextField("Name", text: name(of: account), prompt: Text(account.tool.title)).labelsHidden()
                        .accessibilityLabel("Name of \((path as NSString).lastPathComponent)")
                    Text(hasSessions ? place : "No \(account.tool.title) sessions in \(place) yet").lineLimit(1).truncationMode(.middle).help(path)
                }
            }
            Menu("Add folder") {
                Button("Codex folder…") { choose(.codex) }
                Button("Claude Code folder…") { choose(.claude) }
            }
            .fixedSize()
        } header: { Text("Folders") } footer: {
            SectionNote("For a moved Codex or Claude Code folder, or one for each account. jpy looks in your home folder by itself.")
        }
    }

    private func name(of account: AgentAccount) -> Binding<String> {
        Binding { account.name } set: { name in
            if let index = options.accounts.firstIndex(where: { $0.id == account.id }) { options.accounts[index].name = name }
        }
    }

    private func choose(_ tool: AgentTool) {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.showsHiddenFiles) = (false, true, true)
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.message = "Choose the folder that has \(tool.sessionsFolder) in it."
        panel.prompt = "Add"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { options.addFolder(url, for: tool) }
        }
    }
}
