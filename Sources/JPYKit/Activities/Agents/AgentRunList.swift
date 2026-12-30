import SwiftUI

/// The sessions of the last hour, one line each.
struct AgentRunList: View {
    let runs: [AgentRun]
    let now: Date
    let showsProject: Bool

    var body: some View {
        if runs.isEmpty {
            Notice(symbol: "terminal", title: "No sessions in the last hour")
        } else {
            FadingScroll {
                VStack(spacing: 2) {
                    ForEach(runs) { AgentRunRow(run: $0, now: now, showsProject: showsProject) }
                }
            }
        }
    }
}

private struct AgentRunRow: View {
    let run: AgentRun
    let now: Date
    let showsProject: Bool

    var body: some View {
        let isWorking = run.isWorking(at: now), status = run.status(at: now)
        let project = showsProject ? run.project : nil
        HStack(spacing: 8) {
            Circle()
                .fill(isWorking ? Theme.violet : Theme.tertiary)
                .frame(width: 6, height: 6)
                .frame(width: 10)
            Text(project ?? run.tool.title)
                .font(.islandTitle)
                .foregroundStyle(isWorking ? Theme.primary : Theme.secondary)
                .truncationMode(.middle)
            if project != nil {
                Text(run.tool.title).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
            }
            Spacer(minLength: 4)
            Text(status)
                .font(.islandCaption)
                .foregroundStyle(isWorking ? Theme.primary : Theme.secondary)
                .fixedSize()
        }
        .lineLimit(1)
        .frame(height: 29)
        .help(isWorking ? "Its log is still growing." : "Nothing new in its log. It may be done, run a long command or wait for you.")
        .spoken([project, run.tool.title].compactMap { $0 }.joined(separator: ", "), value: status)
    }
}
