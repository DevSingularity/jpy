import Foundation

struct AgentCompactData {
    var writes: [AgentTool: Date] = [:]
    var limits: [AgentTool: AgentLimits] = [:]

    func item(options: AgentsOptions, now: Date) -> CompactItem? {
        let tools = options.orderedTools
        let working = tools.reduce(nil as AgentTool?) { newest, tool in
            guard let wrote = writes[tool], wrote.addingTimeInterval(45) > now else { return newest }
            if let newest, let previous = writes[newest], previous >= wrote { return newest }
            return tool
        }
        func currentLimit(_ tool: AgentTool) -> AgentLimit? {
            guard let limit = limits[tool]?.fiveHour, !limit.isExpired(at: now) else { return nil }
            return limit
        }
        func workingItem() -> CompactItem? {
            working.map { CompactItem(activity: .agents, symbol: ActivityID.agents.symbol, tint: Theme.violet, text: $0.title) }
        }
        guard options.compact.needsLimits else { return workingItem() }
        let limitTool = options.compact == .both && working != nil
            ? working : tools.first { currentLimit($0) != nil }
        guard let limitTool, let limit = currentLimit(limitTool) else { return workingItem() }
        return CompactItem(
            activity: .agents, symbol: ActivityID.agents.symbol,
            tint: options.isLow(limit) ? Theme.orange : Theme.violet,
            text: limit.remaining.formatted(.percent.precision(.fractionLength(0))),
            leading: options.compact == .both ? limitTool.title : nil
        )
    }

    func nextExpiry(options: AgentsOptions, now: Date) -> Date? {
        let tools = options.orderedTools
        let workExpiries = tools.compactMap { writes[$0]?.addingTimeInterval(45) }
        let limitExpiries = options.compact.needsLimits ? tools.compactMap { limits[$0]?.fiveHour?.resetsAt } : []
        return (workExpiries + limitExpiries).filter { $0 > now }.min()
    }
}
