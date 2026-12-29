import SwiftUI

struct AgentsView: View {
    let model: AgentsModel
    let size: ActivitySize
    @State private var tool: AgentTool = .codex

    var body: some View {
        let snapshot = model.snapshots[tool] ?? AgentSnapshot()

        Tile {
            VStack(spacing: 8) {
                header(snapshot)
                switch snapshot.availability {
                case .loading:
                    Notice(symbol: "terminal", title: "Reading local activity")
                case .missing:
                    Notice(symbol: "terminal", title: "\(tool.title) not detected", message: "Install the CLI and start a session.")
                case .unreadable:
                    Notice(symbol: "exclamationmark.circle", title: "Can’t read activity", message: "Check access to the local session folder.")
                case .ready:
                    HStack(spacing: size == .full ? 26 : 16) {
                        limits(snapshot)
                            .frame(width: size == .full ? 214 : 116)
                        AgentUsageChart(days: snapshot.days)
                            .id(tool)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private func header(_ snapshot: AgentSnapshot) -> some View {
        HStack(spacing: 8) {
            Segments(options: AgentTool.allCases.map { ($0, $0.title) }, selection: $tool, tint: Theme.violet)
                .fixedSize()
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
        let description = [verb, session.project].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .trailing, spacing: 0) {
            HStack(spacing: 5) {
                Circle()
                    .fill(working ? Theme.violet : Theme.tertiary)
                    .frame(width: 5, height: 5)
                Text(size == .half ? verb : description)
                    .foregroundStyle(working ? Theme.primary : Theme.secondary)
            }
            if size == .half, let project = session.project {
                Text(project).foregroundStyle(Theme.secondary)
            }
        }
        .font(.islandCaption)
        .lineLimit(1)
        .help(description)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(working ? "Working, \(description)" : description)
    }

    @ViewBuilder
    private func limits(_ snapshot: AgentSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let limit = snapshot.limits.fiveHour, !limit.isExpired(at: snapshot.now) {
                Text("5-hour limit left")
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                Text(limit.remaining, format: .percent.precision(.fractionLength(0)))
                    .font(.islandHero)
                    .foregroundStyle(Theme.violet)
                    .padding(.vertical, -4)
                LevelBar(level: limit.remaining, tint: Theme.violet, height: 4)
                    .accessibilityLabel("5-hour limit remaining")
                Text("Resets \(limit.resetsAt.formatted(date: .omitted, time: .shortened))")
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .help(limit.resetsAt.formatted(date: .abbreviated, time: .shortened))
            } else {
                let expired = snapshot.limits.fiveHour != nil ||
                    snapshot.limits.weekly?.isExpired(at: snapshot.now) == true
                let activeWeek = snapshot.limits.weekly?.isExpired(at: snapshot.now) == false
                let title = snapshot.limitsUnreadable ? "Can’t read limits"
                    : expired ? (activeWeek ? "5-hour expired" : "Limits expired") : "No limit data yet"
                Notice(
                    symbol: snapshot.limitsUnreadable ? "exclamationmark.circle" : "clock",
                    title: title,
                    message: expired ? "Awaiting update." : "See Settings."
                )
                .help(expired ? "Waiting for a new limit reading." : "See Agents in Settings.")
            }
            if let weekly = snapshot.limits.weekly {
                weeklyLimit(weekly, now: snapshot.now)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func weeklyLimit(_ limit: AgentLimit, now: Date) -> some View {
        let expired = limit.isExpired(at: now)
        let remaining = limit.remaining.formatted(.percent.precision(.fractionLength(0)))
        let reset = limit.resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        let detail = "Week \(remaining) left · Resets \(reset)"
        return Text(expired ? "Weekly limit expired" : (size == .full ? detail : "Week \(remaining) left"))
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
            .help(expired ? "Weekly limit expired" : detail)
            .accessibilityLabel(expired ? "Weekly limit expired" : detail)
    }
}

private struct AgentUsageChart: View {
    let days: [AgentDay]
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
            Text(current.map { "\(dateLabel($0.date)) · \(($0.tokens ?? 0).formatted())" } ?? "Tokens · 14 days")
                .font(.islandCaption)
                .foregroundStyle(current == nil ? Theme.secondary : Theme.primary)
                .lineLimit(1)
                .help("Input and output tokens, including cache writes and excluding cache reads.")
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days) { day in
                    GeometryReader { proxy in
                        let height = Double(day.tokens ?? 0) / peak * proxy.size.height
                        RoundedRectangle(cornerRadius: 2)
                            .fill(day.date == hovered ? Theme.primary : (height > 0 ? Theme.violet : Theme.track))
                            .frame(height: max(2, height))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                    .contentShape(.rect)
                    .onHover { inside in
                        if inside { hovered = day.date }
                        else if hovered == day.date { hovered = nil }
                    }
                    .help("\(dateLabel(day.date)) · \((day.tokens ?? 0).formatted()) tokens")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
                    .accessibilityValue("\((day.tokens ?? 0).formatted()) tokens")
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

    private func dateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }
}
