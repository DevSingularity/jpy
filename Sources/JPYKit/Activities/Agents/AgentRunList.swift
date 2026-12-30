import SwiftUI

/// The sessions of the last day, one line each.
struct AgentRunList: View {
    let runs: [AgentRun]
    let title: (AgentSource) -> String
    let now: Date
    let showsProject: Bool
    let copy: (String) -> Void
    let showFolder: (String) -> Void

    var body: some View {
        if runs.isEmpty {
            Notice(symbol: "terminal", title: "No sessions in the last day")
        } else {
            FadingScroll(bleeds: true) {
                VStack(spacing: 2) {
                    ForEach(runs) { AgentRunRow(run: $0, title: title($0.source), now: now, showsProject: showsProject, copy: copy, showFolder: showFolder) }
                }
            }
        }
    }
}

private struct AgentRunRow: View {
    let run: AgentRun
    /// The tool, or the name people gave the account.
    let title: String
    let now: Date
    let showsProject: Bool
    let copy: (String) -> Void
    let showFolder: (String) -> Void
    @State private var copied = 0
    @State private var saysCopied = false

    var body: some View {
        let isWorking = run.isWorking(at: now), status = run.status(at: now)
        let project = showsProject ? run.project : nil
        let line = HStack(spacing: 8) {
            Circle()
                .fill(isWorking ? Theme.violet : Theme.tertiary)
                .frame(width: 6, height: 6)
                .frame(width: 10)
            Text(project ?? title)
                .font(.islandTitle)
                .foregroundStyle(isWorking ? Theme.primary : Theme.secondary)
                .truncationMode(.middle)
            if project != nil {
                Text(title).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
            }
            Spacer(minLength: 4)
            Text(saysCopied ? "Copied" : status)
                .font(.islandCaption)
                .foregroundStyle(saysCopied ? Theme.violet : isWorking ? Theme.primary : Theme.secondary)
                .fixedSize()
        }
        .lineLimit(1)
        .help(isWorking ? "Its log is still growing." : "Nothing new in its log. It may be done, run a long command or wait for you.")
        .spoken([project, title].compactMap { $0 }.joined(separator: ", "), value: status)
        HStack(spacing: 4) {
            line
            if let folder = run.folder { actions(folder, isWorking: isWorking, name: project ?? title) }
        }
        .frame(height: 29)
        .task(id: copied) {
            guard saysCopied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { saysCopied = false }
        }
    }

    private func actions(_ folder: String, isWorking: Bool, name: String) -> some View {
        Menu {
            // Going on in two places at once would mix up the session.
            if !isWorking, let command = run.resumeCommand { Button("Copy command to go on") { take(command) } }
            Button("Copy folder path") { take(folder) }
            Button("Show folder in Finder") { showFolder(folder) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.secondary)
                .frame(width: 24, height: 24).contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Go on with this session, or find its folder")
        .accessibilityLabel("Actions for \(name)")
    }

    private func take(_ text: String) {
        copy(text)
        saysCopied = true
        copied += 1
        AccessibilityNotification.Announcement("Copied").post()
    }
}
