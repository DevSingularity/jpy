import SwiftUI

struct AgentsView: View {
    private enum Pane: Hashable {
        case source(AgentSource), recent
    }

    let model: AgentsModel
    let size: ActivitySize
    @State private var selected: Pane?

    var body: some View {
        let options = model.options
        let sources = options.sources
        // With only Claude Code on this Mac, nobody should land on "Codex not found".
        let first = sources.first { model.snapshots[$0]?.availability != .missing } ?? sources[0]
        let pane = selected ?? (options.hero == .sessions || !model.live.waiting.isEmpty ? .recent : .source(first))

        Tile {
            VStack(spacing: 8) {
                header(pane, sources: sources)
                switch pane {
                case .recent:
                    let live = model.live.shown
                    let now = (sources.compactMap { model.snapshots[$0]?.now } + live.map(\.heard)).max() ?? .distantPast
                    let rows = AgentRow.list(sources.flatMap { model.snapshots[$0]?.runs ?? [] }, live: live, at: now)
                    if now == .distantPast { reading } else {
                        AgentRowList(rows: rows, title: options.title, now: now, showsProject: options.showsProject,
                                     show: model.live.show, copy: model.copy, showFolder: model.showFolder)
                    }
                case .source(let source):
                    usage(model.snapshots[source] ?? AgentSnapshot(), of: source)
                }
            }
        }
        .onChange(of: sources) { _, _ in selected = nil }
        .onChange(of: options.hero) { _, _ in selected = nil }
    }

    private var reading: some View { Notice(symbol: "terminal", title: "Loading activity") }

    @ViewBuilder
    private func usage(_ snapshot: AgentSnapshot, of source: AgentSource) -> some View {
        switch snapshot.availability {
        case .loading:
            reading
        case .missing:
            Notice(symbol: "terminal", title: "\(model.options.title(of: source)) not found", message: "Install it and start a session,\nor choose its folder in Settings.",
                   actionTitle: model.openSettings == nil ? nil : "Open Settings", action: model.openSettings)
        case .unreadable:
            Notice(symbol: "exclamationmark.circle", title: "Could not read activity", message: "Check that jpy may open its session folder.")
        case .ready:
            HStack(alignment: .top, spacing: size == .full ? 26 : 16) {
                AgentLimitPanel(snapshot: snapshot, options: model.options, size: size, setUp: source.tool == .claude ? model.openSettings : nil)
                    .frame(width: size == .full ? 214 : 116)
                // Without names there is nothing to tell apart.
                if model.options.showsProject, model.options.chart == .projects {
                    AgentProjects(spending: snapshot.spending, size: size) { model.options.chart = .days }
                } else {
                    AgentUsageChart(days: snapshot.days, tokensLead: model.options.hero == .tokens,
                                    showProjects: model.options.showsProject ? { model.options.chart = .projects } : nil)
                        .id(source)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func header(_ pane: Pane, sources: [AgentSource]) -> some View {
        let snapshot = if case .source(let source) = pane { model.snapshots[source] ?? AgentSnapshot() } else { AgentSnapshot() }
        let waiting = model.live.waiting.count
        let panes: [(value: Pane, title: String)] = sources.map { (.source($0), model.options.title(of: $0)) } + [(.recent, waiting > 0 ? "Recent · \(waiting)" : "Recent")]
        return HStack(spacing: 8) {
            // Several accounts with long names need more room than there is.
            ViewThatFits(in: .horizontal) {
                Segments(options: panes, selection: Binding { pane } set: { selected = $0 }, tint: Theme.violet).fixedSize()
                AgentPaneMenu(titles: panes.map(\.title), current: panes.first { $0.value == pane }?.title ?? "") { selected = panes[$0].value }
            }
            .layoutPriority(1)
            HStack(spacing: 6) {
                if snapshot.incomplete, snapshot.availability == .ready {
                    Image(systemName: "exclamationmark.circle")
                        .font(.islandBody)
                        .foregroundStyle(Theme.secondary)
                        .help("Some local session files could not be read.")
                        .accessibilityLabel("Some local session files could not be read")
                }
                if let session = snapshot.session {
                    status(session, working: snapshot.now < session.workingUntil)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func status(_ session: AgentSession, working: Bool) -> some View {
        let verb = working ? session.verb.rawValue : "Idle"
        let project = model.options.showsProject ? session.project : nil
        let description = [verb, project].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 5) {
            Circle()
                .fill(working ? Theme.violet : Theme.tertiary)
                .frame(width: 5, height: 5)
            Text(size == .half ? verb : description)
                .truncationMode(.middle)
                .foregroundStyle(working ? Theme.primary : Theme.secondary)
        }
        .font(.islandCaption)
        .lineLimit(1)
        .fixedSize(horizontal: size == .half, vertical: false)
        .help(description)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(working ? "Working, \(description)" : description)
    }

}

private struct AgentPaneMenu: View {
    let titles: [String]
    let current: String
    let choose: (Int) -> Void

    var body: some View {
        Menu {
            ForEach(titles.indices, id: \.self) { index in Button(titles[index]) { choose(index) } }
        } label: {
            HStack(spacing: 4) {
                Text(current).font(.islandBody).foregroundStyle(Color.black).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.black).accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Theme.violet, in: .capsule)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Choose an account")
        .accessibilityLabel("Account")
        .accessibilityValue(current)
    }
}

private struct AgentUsageChart: View {
    let days: [AgentDay]
    let tokensLead: Bool
    let showProjects: (() -> Void)?
    @State private var hovered: Date?

    var body: some View {
        if days.contains(where: { $0.tokens != nil || !$0.isRead }) {
            chart
        } else {
            Notice(symbol: "chart.bar", title: "No usage in 14 days")
        }
    }

    private var chart: some View {
        let peak = Double(max(1, days.compactMap(\.tokens).max() ?? 0))
        let current = days.first(where: { $0.date == hovered })
        let isReading = days.contains { !$0.isRead }
        return VStack(alignment: .leading, spacing: 4) {
            AgentChartHead(title: current.map { "\(dateLabel($0.date)) · \($0.isRead ? $0.tokens?.shortAgentCount ?? "No data" : "Being read")" }
                 ?? (isReading ? days.last?.isRead == true ? "Loading older days" : "Loading usage" : tokensLead ? "Daily tokens" : "Tokens · 14 days"),
                           isLit: current != nil, symbol: "folder.fill", label: "Show share of each project", toggle: showProjects)
                .help("Input and output tokens, including cache writes and excluding cache reads.")
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days) { day in
                    column(day, peak: peak)
                    .contentShape(.rect)
                    .onHover { inside in
                        if inside { hovered = day.date }
                        else if hovered == day.date { hovered = nil }
                    }
                    .help("\(dateLabel(day.date)) · \(dayCount(day))")
                    .spoken(day.date.formatted(date: .complete, time: .omitted), value: dayCount(day))
                }
            }
            HStack {
                if let first = days.first { Text(dateLabel(first.date)) }
                Spacer()
                Text("Today")
            }
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func column(_ day: AgentDay, peak: Double) -> some View {
        let isHovered = day.date == hovered
        if day.isRead {
            GeometryReader { proxy in
                let height = Double(day.tokens ?? 0) / peak * proxy.size.height
                RoundedRectangle(cornerRadius: 2)
                    .fill(height > 0 && !isHovered ? AnyShapeStyle(Theme.lit(Theme.violet)) : AnyShapeStyle(isHovered ? Theme.primary : Theme.track))
                    .frame(height: max(2, height))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        } else {
            // Hollow, so it cannot pass for a day without use, and low, so it cannot pass for the busiest one.
            RoundedRectangle(cornerRadius: 2).strokeBorder(isHovered ? Theme.primary : Theme.track, lineWidth: 1)
                .frame(height: 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func dayCount(_ day: AgentDay) -> String {
        day.isRead ? day.tokens.map { "\($0.formatted()) tokens" } ?? "No usage recorded" : "Being read"
    }

    private func dateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }
}
