import Foundation

struct LimitAlert: Equatable {
    enum Reason { case runsOut, unused }
    var tool: AgentTool
    var reason: Reason
    var remaining: Double

    var event: HUDEvent {
        let percent = "\(Int((remaining * 100).rounded()))%"
        return HUDEvent(kind: .limit, symbol: reason == .runsOut ? "gauge.with.dots.needle.0percent" : "clock.arrow.circlepath",
                        tint: reason == .runsOut ? Theme.orange : Theme.violet, level: nil,
                        text: reason == .runsOut ? "\(tool.title) \(percent) left" : "\(tool.title) \(percent) unused")
    }
}

/// Warns once per limit window.
struct LimitAlerts {
    private struct Key: Hashable {
        var tool: AgentTool
        var window: AgentLimitWindow
        var reason: LimitAlert.Reason
    }

    private var warned: [Key: Date] = [:]

    /// One at a time, so two warnings never replace each other on screen.
    mutating func next(limits: [AgentTool: AgentLimits], tools: [AgentTool], now: Date) -> LimitAlert? {
        for tool in tools {
            for window in AgentLimitWindow.allCases {
                guard let limit = limits[tool]?[window], !limit.isExpired(at: now) else { continue }
                // Early in a window the pace says little.
                if limit.remaining <= 0.5, limit.projectedRunout(at: now, in: window) != nil,
                   mark(Key(tool: tool, window: window, reason: .runsOut), limit) {
                    return LimitAlert(tool: tool, reason: .runsOut, remaining: limit.remaining)
                }
                if window == .weekly, limit.resetsSoonWithMostUnused(at: now),
                   mark(Key(tool: tool, window: window, reason: .unused), limit) {
                    return LimitAlert(tool: tool, reason: .unused, remaining: limit.remaining)
                }
            }
        }
        return nil
    }

    /// Reset times drift by seconds between readings of the same window.
    private mutating func mark(_ key: Key, _ limit: AgentLimit) -> Bool {
        if let old = warned[key], abs(old.timeIntervalSince(limit.resetsAt)) < 600 { return false }
        warned[key] = limit.resetsAt
        return true
    }
}
