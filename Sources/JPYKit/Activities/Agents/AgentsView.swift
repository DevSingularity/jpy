import SwiftUI

struct AgentsView: View {
    private enum Pane: Hashable {
        case live, tool(AgentTool)
    }

    let model: AgentsModel
    let size: ActivitySize
    @State private var selected: Pane?
    /// Set to see the list while a question waits.
    @State private var showsList = false
    @State private var chosen: UUID?

    var body: some View {
        let options = model.options
        let tools = options.orderedTools
        let questions = options.followsSessions ? model.live.questions : []
        let pane = pane(tools, asks: !questions.isEmpty)

        Tile {
            if pane == .live, !showsList, let index = questions.firstIndex(where: { $0.question.id == chosen }) ?? questions.indices.first {
                AgentQuestionPane(live: model.live, session: questions[index].session, question: questions[index].question,
                                  others: questions.count - 1, size: size) { showsList = true }
                    .id(questions[index].question.id)
            } else {
                VStack(spacing: 8) {
                    header(pane, tools: tools, waiting: questions.count)
                    switch pane {
                    case .live:
                        AgentSessionList(live: model.live, showsProject: options.showsProject) { question in
                            chosen = question
                            showsList = false
                        }
                    case .tool(let tool):
                        usage(model.snapshots[tool] ?? AgentSnapshot(), of: tool)
                    }
                }
            }
        }
        .onChange(of: tools) { _, _ in selected = nil }
        .onChange(of: questions.map(\.question.id)) { old, new in
            if new.contains(where: { !old.contains($0) }) { showsList = false }
        }
    }

    private func pane(_ tools: [AgentTool], asks: Bool) -> Pane {
        guard model.options.followsSessions else {
            if case .tool(let tool) = selected, tools.contains(tool) { return .tool(tool) }
            return .tool(tools[0])
        }
        if let selected { return selected }
        return asks || model.options.opensOnSessions && !model.live.shown.isEmpty ? .live : .tool(tools[0])
    }

    @ViewBuilder
    private func usage(_ snapshot: AgentSnapshot, of tool: AgentTool) -> some View {
        switch snapshot.availability {
        case .loading:
            Notice(symbol: "terminal", title: "Reading local activity")
        case .missing:
            Notice(symbol: "terminal", title: "\(tool.title) not detected", message: "Install the CLI and start a session.")
        case .unreadable:
            Notice(symbol: "exclamationmark.circle", title: "Can’t read activity", message: "Check access to the local session folder.")
        case .ready:
            HStack(alignment: .top, spacing: size == .full ? 26 : 16) {
                AgentLimitPanel(snapshot: snapshot, options: model.options, size: size)
                    .frame(width: size == .full ? 214 : 116)
                AgentUsageChart(days: snapshot.days, tokensLead: model.options.hero == .tokens)
                    .id(tool)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func header(_ pane: Pane, tools: [AgentTool], waiting: Int) -> some View {
        let live: [(value: Pane, title: String)] = model.options.followsSessions ? [(.live, waiting > 0 ? "Live · \(waiting)" : "Live")] : []
        let panes = live + tools.map { (.tool($0), $0.title) }
        return HStack(spacing: 8) {
            if panes.count == 1 {
                Text(panes[0].title)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.primary)
                    .frame(height: 28)
            } else {
                Segments(options: panes, selection: Binding { pane } set: { selected = $0; showsList = true }, tint: Theme.violet)
                    .fixedSize()
            }
            Group {
                switch pane {
                case .live: liveSummary
                case .tool(let tool): reading(model.snapshots[tool] ?? AgentSnapshot())
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var liveSummary: some View {
        let working = model.live.shown.count { $0.state == .working }
        if working > 0 {
            Text("\(working) working")
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
        }
    }

    private func reading(_ snapshot: AgentSnapshot) -> some View {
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
    }

    private func status(_ session: AgentSession, working: Bool) -> some View {
        let verb = working ? session.verb.rawValue : "Idle"
        let project = model.options.showsProject ? session.project : nil
        let description = [verb, project].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .trailing, spacing: 0) {
            HStack(spacing: 5) {
                Circle()
                    .fill(working ? Theme.violet : Theme.tertiary)
                    .frame(width: 5, height: 5)
                Text(size == .half ? verb : description)
                    .truncationMode(.middle)
                    .foregroundStyle(working ? Theme.primary : Theme.secondary)
            }
            if size == .half, let project {
                Text(project).truncationMode(.middle).foregroundStyle(Theme.secondary)
            }
        }
        .font(.islandCaption)
        .lineLimit(1)
        .help(description)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(working ? "Working, \(description)" : description)
    }

}

private struct AgentUsageChart: View {
    let days: [AgentDay]
    let tokensLead: Bool
    @State private var hovered: Date?

    var body: some View {
        if days.contains(where: { $0.tokens != nil }) {
            chart
        } else {
            Notice(symbol: "chart.bar", title: "No usage in 14 days")
        }
    }

    private var chart: some View {
        let peak = Double(max(1, days.compactMap(\.tokens).max() ?? 0))
        let current = days.first(where: { $0.date == hovered })
        return VStack(alignment: .leading, spacing: 4) {
            Text(current.map { "\(dateLabel($0.date)) · \($0.tokens?.shortAgentCount ?? "No data")" }
                 ?? (tokensLead ? "Daily tokens" : "Tokens · 14 days"))
                .font(.islandCaption)
                .foregroundStyle(current == nil ? Theme.secondary : Theme.primary)
                .lineLimit(1)
                .help("Input and output tokens, including cache writes and excluding cache reads.")
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days) { day in
                    GeometryReader { proxy in
                        let height = Double(day.tokens ?? 0) / peak * proxy.size.height
                        RoundedRectangle(cornerRadius: 2)
                            .fill(height > 0 && day.date != hovered ? AnyShapeStyle(Theme.lit(Theme.violet))
                                  : AnyShapeStyle(day.date == hovered ? Theme.primary : Theme.track))
                            .frame(height: max(2, height))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                    .contentShape(.rect)
                    .onHover { inside in
                        if inside { hovered = day.date }
                        else if hovered == day.date { hovered = nil }
                    }
                    .help("\(dateLabel(day.date)) · \(dayCount(day))")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
                    .accessibilityValue(dayCount(day))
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

    private func dayCount(_ day: AgentDay) -> String {
        day.tokens.map { "\($0.formatted()) tokens" } ?? "No usage recorded"
    }

    private func dateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }
}
