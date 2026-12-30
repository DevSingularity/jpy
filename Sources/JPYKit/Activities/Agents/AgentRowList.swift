import SwiftUI

/// The sessions of the last hour, one line each.
struct AgentRowList: View {
    let rows: [AgentRow]
    let now: Date
    let showsProject: Bool
    let show: (AgentSessionID) -> Void
    @FocusState private var focused: AgentSessionID?

    var body: some View {
        if rows.isEmpty {
            Notice(symbol: "terminal", title: "No sessions in the last hour")
        } else {
            ScrollViewReader { proxy in
                FadingScroll {
                    VStack(spacing: 2) {
                        ForEach(rows) { row in
                            AgentRowView(row: row, now: now, showsProject: showsProject, show: show)
                                .focused($focused, equals: row.id)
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
    let now: Date
    let showsProject: Bool
    let show: (AgentSessionID) -> Void
    @State private var hovering = false

    private var project: String? { showsProject ? row.project : nil }
    private var name: String { [project, row.id.tool.title].compactMap { $0 }.joined(separator: ", ") }

    var body: some View {
        if row.isLive {
            Button { show(row.id) } label: {
                line.background(hovering ? Theme.raisedHover : .clear, in: .rect(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(BareButtonStyle())
            .onHover { hovering = $0 }
            .onKeyPress(.return) { show(row.id); return .handled }
            .help("\(row.state.help) Click to go to its terminal.")
            .accessibilityLabel(name)
            .accessibilityValue(row.status(at: now))
            .accessibilityHint("Goes to its terminal")
        } else {
            line.help(row.state.help).spoken(name, value: row.status(at: now))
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
            Text(project ?? row.id.tool.title)
                .font(.islandTitle)
                .foregroundStyle(row.state.isActive ? Theme.primary : Theme.secondary)
                .truncationMode(.middle)
            if project != nil {
                Text(row.id.tool.title).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
            }
            Spacer(minLength: 4)
            Text(row.status(at: now))
                .font(.islandCaption)
                .foregroundStyle(row.state == .waiting ? Theme.orange : row.state.isActive ? Theme.primary : Theme.secondary)
                .fixedSize()
        }
        .lineLimit(1)
        .frame(height: 29)
        .contentShape(.rect)
    }
}
