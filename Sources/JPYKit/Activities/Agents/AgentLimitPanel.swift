import SwiftUI

struct AgentLimitPanel: View {
    let snapshot: AgentSnapshot
    let options: AgentsOptions
    let size: ActivitySize
    /// Only for a tool whose limits need a step by the person.
    var setUp: (() -> Void)?

    private var fiveHour: AgentLimit? {
        guard let limit = snapshot.limits.fiveHour, !limit.isExpired(at: snapshot.now) else { return nil }
        return limit
    }

    private var limitState: String {
        if snapshot.limitsUnreadable { return "Could not read limits" }
        if snapshot.limits.fiveHour != nil {
            return snapshot.limits.weekly?.isExpired(at: snapshot.now) == false ? "5h limit expired" : "Limits expired"
        }
        if snapshot.limits.weekly?.isExpired(at: snapshot.now) == true { return "Limits expired" }
        return "No limits yet"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if options.hero == .tokens, let total = AgentDay.total(snapshot.days) {
                Text("Tokens · \(AgentDay.span(snapshot.days).lowercased())")
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                Text(total.shortAgentCount)
                    .font(.islandHero)
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .padding(.vertical, -4)
                    .accessibilityLabel("\(total.formatted()) tokens, \(AgentDay.span(snapshot.days).lowercased())")
                if let fiveHour {
                    tokenLeadLimit(fiveHour)
                } else {
                    if let setUp, snapshot.limits == AgentLimits(), !snapshot.limitsUnreadable {
                        Button("Set up limits", action: setUp).buttonStyle(IslandButtonStyle()).padding(.top, 4)
                    } else {
                        Text(limitState)
                            .font(.islandCaption)
                            .foregroundStyle(Theme.secondary)
                            .help("See Agents in Settings.")
                    }
                }
            } else if let fiveHour {
                limitHero(fiveHour)
            } else {
                let expired = limitState.contains("expired")
                let needsSetup = snapshot.limits == AgentLimits() && !snapshot.limitsUnreadable
                Notice(symbol: snapshot.limitsUnreadable ? "exclamationmark.circle" : "clock", title: limitState,
                       message: expired ? "New ones come with the next answer." : needsSetup && setUp != nil ? nil : "See Agents in Settings.",
                       actionTitle: needsSetup && setUp != nil ? "Set up" : nil, action: setUp)
            }
            // Half a page has room for the week only when it is the one that matters.
            if let week = snapshot.limits.weekly, size == .full || options.hero == .tokens || fiveHour == nil || needsAttention(week) {
                weekly(week)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func limitHero(_ limit: AgentLimit) -> some View {
        let warning = limit.projectedRunout(at: snapshot.now, in: .fiveHour)
        let tint = options.isLow(limit) ? Theme.orange : Theme.violet
        let reset = Text("\(limit.remaining == 0 ? "Back" : "Resets") \(limit.resetsAt.formatted(date: .omitted, time: .shortened))")
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
            .help(fiveHourDetail(limit, warning: warning))
        // Half a page may need a line for the week as well.
        return VStack(alignment: .leading, spacing: size == .full ? 5 : 3) {
            Text(caption(limit, warning: warning))
                .font(.islandCaption)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(warning == nil ? Theme.secondary : Theme.primary)
                .help(fiveHourDetail(limit, warning: warning))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(limit.remaining == 0 ? timeLeft(limit) : percent(limit))
                    .font(.islandHero)
                    .opticalMargin(limit.remaining == 0 ? timeLeft(limit) : percent(limit))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .foregroundStyle(Theme.primary)
                    .contentTransition(.numericText())
                if size == .full {
                    Spacer(minLength: 0)
                    reset
                }
            }
            .padding(.vertical, -6)
            // The week then stands on the line of the dates beside it.
            if size == .full { Spacer(minLength: 0) }
            paceBar(limit, tint: tint)
            if size == .half { reset }
        }
        .padding(.bottom, size == .full ? 3 : 1)
    }

    private func caption(_ limit: AgentLimit, warning: Date?) -> String {
        guard limit.remaining > 0 else { return size == .full ? "5-hour limit reached, back in" : "Limit back in" }
        guard let warning else { return "5-hour limit left" }
        // Early in a window the pace says little.
        guard limit.remaining <= 0.5 else { return "5h left · At risk" }
        return size == .full ? "5h left, until about \(time(warning))" : "Until about \(time(warning))"
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    private func timeLeft(_ limit: AgentLimit) -> String {
        let minutes = max(1, Int((limit.resetsAt.timeIntervalSince(snapshot.now) / 60).rounded(.up)))
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
    }

    private func tokenLeadLimit(_ limit: AgentLimit) -> some View {
        let warning = limit.projectedRunout(at: snapshot.now, in: .fiveHour)
        let tint = options.isLow(limit) ? Theme.orange : Theme.violet
        let reset = limit.resetsAt.formatted(date: .omitted, time: .shortened)
        let caption = if limit.remaining == 0 { "5h limit back \(reset)" }
            else if size == .full, let warning, limit.remaining <= 0.5 { "5h \(percent(limit)) left · Until about \(time(warning))" }
            else if warning != nil { "5h \(percent(limit)) · At risk" }
            else if size == .full { "5h \(percent(limit)) left · Resets \(reset)" }
            else { "5h \(percent(limit)) · \(reset)" }
        return VStack(alignment: .leading, spacing: 2) {
            paceBar(limit, tint: tint)
            Text(caption)
                .font(.islandCaption)
                .foregroundStyle(options.isLow(limit) ? Theme.orange : Theme.secondary)
                .lineLimit(1)
                .help(fiveHourDetail(limit, warning: warning))
                .accessibilityLabel(fiveHourDetail(limit, warning: warning))
        }
    }

    private func paceBar(_ limit: AgentLimit, tint: Color) -> some View {
        LevelBar(level: limit.remaining, tint: .clear, height: 4)
            .overlay {
                GeometryReader { proxy in
                    Capsule().fill(Theme.lit(tint))
                        .frame(width: proxy.size.width * limit.remaining)
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            }
            .overlay {
                if options.showsPace, let pace = limit.evenPace(at: snapshot.now, for: .fiveHour) {
                    GeometryReader { proxy in
                        Capsule().fill(Theme.primary)
                            .frame(width: 2, height: 8)
                            .position(x: max(1, min(proxy.size.width - 1, proxy.size.width * pace)), y: 2)
                    }
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                }
            }
            .accessibilityLabel("5-hour limit remaining")
            .help(options.showsPace ? "The white mark shows how much would be left at an even pace." : "5-hour limit remaining")
    }

    private func needsAttention(_ week: AgentLimit) -> Bool {
        options.isLow(week) || week.resetsSoonWithMostUnused(at: snapshot.now) || week.projectedRunout(at: snapshot.now, in: .weekly) != nil
    }

    private func weekly(_ limit: AgentLimit) -> some View {
        let expired = limit.isExpired(at: snapshot.now)
        let soon = limit.resetsSoonWithMostUnused(at: snapshot.now)
        let runout = limit.projectedRunout(at: snapshot.now, in: .weekly)
        let reset = limit.resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        let status = if expired { "Weekly limit expired" }
            else if limit.remaining == 0 { "Weekly limit reached" }
            else if soon { "Week \(percent(limit)) unused" }
            else if runout != nil { "Week \(percent(limit)) · At risk" }
            else { "Week \(percent(limit)) left" }
        let detail = expired ? status : "\(status) · Resets \(reset)"
        return ViewThatFits(in: .horizontal) {
            if size == .full { Text(detail) }
            // With a 12-hour clock.
            if size == .full, !expired { Text("\(status) · \(reset)") }
            Text(status)
        }
        .font(.islandCaption)
        .foregroundStyle(!expired && options.isLow(limit) ? Theme.orange : Theme.secondary)
        .lineLimit(1)
        .help(detail)
        .accessibilityLabel(detail)
    }

    private func fiveHourDetail(_ limit: AgentLimit, warning: Date?) -> String {
        let value = "\(percent(limit)) left in the 5-hour limit. Resets \(limit.resetsAt.formatted(date: .abbreviated, time: .shortened))."
        guard let warning, limit.remaining > 0 else { return value }
        return "\(value) At this pace, it may run out by \(warning.formatted(date: .omitted, time: .shortened))."
    }

    private func percent(_ limit: AgentLimit) -> String {
        limit.remaining.formatted(.percent.precision(.fractionLength(0)))
    }
}

extension UInt64 {
    var shortAgentCount: String {
        let compact = formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
        if compact.count <= 7 { return compact }
        return formatted(.number.notation(.scientific).precision(.significantDigits(1...3)))
    }
}
