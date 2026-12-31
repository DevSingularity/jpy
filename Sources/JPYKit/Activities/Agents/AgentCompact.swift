import Foundation

struct AgentCompactData {
    var writes: [AgentSource: Date] = [:]
    var limits: [AgentSource: AgentLimits] = [:]
    var runs: [AgentRun] = []

    func item(options: AgentsOptions, now: Date) -> CompactItem? {
        let sources = options.sources
        if options.compact == .sessions {
            let count = runs.count { sources.contains($0.source) && $0.isWorking(at: now) }
            return count == 0 ? nil : CompactItem(activity: .agents, symbol: ActivityID.agents.symbol, tint: Theme.violet, text: "\(count) working")
        }
        let working = sources.reduce(nil as AgentSource?) { newest, source in
            guard let wrote = writes[source], wrote.addingTimeInterval(45) > now else { return newest }
            if let newest, let previous = writes[newest], previous >= wrote { return newest }
            return source
        }
        func currentLimit(_ source: AgentSource) -> AgentLimit? {
            guard let limit = limits[source]?.fiveHour, !limit.isExpired(at: now) else { return nil }
            return limit
        }
        func workingItem() -> CompactItem? {
            working.map { CompactItem(activity: .agents, symbol: ActivityID.agents.symbol, tint: Theme.violet, text: options.title(of: $0)) }
        }
        guard options.compact.needsLimits else { return workingItem() }
        let limited = options.compact == .both && working != nil
            ? working : sources.first { currentLimit($0) != nil }
        guard let limited, let limit = currentLimit(limited) else { return workingItem() }
        if limit.remaining == 0 {
            let time = limit.resetsAt.formatted(date: .omitted, time: .shortened)
            return CompactItem(activity: .agents, symbol: "clock.arrow.circlepath", tint: options.isLow(limit) ? Theme.orange : Theme.violet, text: time,
                               leading: options.compact == .both ? options.title(of: limited) : nil, spoken: "\(options.title(of: limited)) limit reached, back at \(time)")
        }
        return CompactItem(
            activity: .agents, symbol: ActivityID.agents.symbol,
            tint: options.isLow(limit) ? Theme.orange : Theme.violet,
            text: limit.remaining.formatted(.percent.precision(.fractionLength(0))),
            leading: options.compact == .both ? options.title(of: limited) : nil
        )
    }

    func nextExpiry(options: AgentsOptions, now: Date) -> Date? {
        let sources = options.sources
        let workExpiries = sources.compactMap { writes[$0]?.addingTimeInterval(45) }
        let limitExpiries = options.compact.needsLimits ? sources.compactMap { limits[$0]?.fiveHour?.resetsAt } : []
        let runExpiries = options.compact == .sessions ? runs.map(\.workingUntil) : []
        return (workExpiries + limitExpiries + runExpiries).filter { $0 > now }.min()
    }
}
