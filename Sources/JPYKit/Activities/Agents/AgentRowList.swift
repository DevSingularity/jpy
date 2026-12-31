import SwiftUI

/// The sessions of the last day, one line each.
struct AgentRowList: View {
    let rows: [AgentRow]
    let title: (AgentSource) -> String
    let now: Date
    let showsProject: Bool
    let show: (AgentSessionID) -> Bool
    let copy: (String) -> Void
    let showFolder: (String) -> Void
    @FocusState private var focused: AgentSessionID?

    var body: some View {
        if rows.isEmpty {
            Notice(symbol: "terminal", title: "No sessions in the last day")
        } else {
            ScrollViewReader { proxy in
                FadingScroll(bleeds: true) {
                    VStack(spacing: 2) {
                        ForEach(rows) { row in
                            AgentRowView(row: row, title: row.source.map(title) ?? row.id.tool.title, now: now, showsProject: showsProject,
                                         focused: $focused, show: show, copy: copy, showFolder: showFolder)
                        }
                    }
                }
                .arrowKeys(through: rows.filter(\.isLive).map(\.id), focus: $focused)
                .onChange(of: focused) { if let focused { proxy.scrollTo(focused) } }
            }
        }
    }
}

private struct AgentRowView: View {
    let row: AgentRow
    /// The tool, or the name people gave the account.
    let title: String
    let now: Date
    let showsProject: Bool
    let focused: FocusState<AgentSessionID?>.Binding
    let show: (AgentSessionID) -> Bool
    let copy: (String) -> Void
    let showFolder: (String) -> Void
    @State private var hovering = false
    /// Stands in for the state for a moment.
    @State private var said: String?
    @State private var count = 0

    private var project: String? { showsProject ? row.project : nil }
    private var name: String { [project, title].compactMap { $0 }.joined(separator: ", ") }

    var body: some View {
        HStack(spacing: 4) {
            if row.isLive {
                Button(action: goThere) {
                    line.background(hovering ? Theme.raisedHover : .clear, in: .rect(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(BareButtonStyle())
                .focused(focused, equals: row.id)
                .onHover { hovering = $0 }
                .onKeyPress(.return) { goThere(); return .handled }
                .help("\(row.state.help) Click to go to its terminal.")
                .accessibilityLabel(name)
                .accessibilityValue(row.status(at: now))
                .accessibilityHint("Goes to its terminal")
            } else {
                line.help(row.state.help).spoken(name, value: row.status(at: now))
            }
            if let folder = row.folder { actions(folder) }
        }
        .task(id: count) {
            guard said != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { said = nil }
        }
    }

    private var line: some View {
        HStack(spacing: 8) {
            Group {
                if let symbol = row.state.symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.orange)
                } else {
                    Circle().fill(row.state.isActive ? Theme.violet : Theme.tertiary).frame(width: 6, height: 6)
                }
            }
            .frame(width: 14)
            Text(project ?? title)
                .font(.islandTitle)
                .foregroundStyle(row.state.isActive ? Theme.primary : Theme.secondary)
                .truncationMode(.middle)
            if project != nil {
                Text(title).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
            }
            Spacer(minLength: 4)
            Text(said ?? row.status(at: now))
                .font(.islandCaption)
                .foregroundStyle(said != nil ? Theme.violet : row.state == .waiting ? Theme.orange : row.state.isActive ? Theme.primary : Theme.secondary)
                .fixedSize()
        }
        .lineLimit(1)
        .frame(height: 29)
        .contentShape(.rect)
    }

    private func actions(_ folder: String) -> some View {
        Menu {
            if let command = row.resumeCommand { Button("Copy command to go on") { take(command) } }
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
        .accessibilityLabel("Actions for \(project ?? title)")
    }

    private func goThere() {
        if !show(row.id) { say("No terminal found") }
    }

    private func take(_ text: String) {
        copy(text)
        say("Copied")
    }

    private func say(_ text: String) {
        said = text
        count += 1
        AccessibilityNotification.Announcement(text).post()
    }
}
