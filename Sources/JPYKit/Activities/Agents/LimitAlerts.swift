import Foundation

struct LimitAlert: Equatable {
    enum Reason { case runsOut, unused, back }
    var source: AgentSource
    var reason: Reason
    var remaining: Double
    var name: String?

    private var title: String { name ?? source.tool.title }

    var event: HUDEvent {
        if reason == .back {
            return HUDEvent(kind: .limit, symbol: "checkmark.circle.fill", tint: Theme.violet, level: nil, text: "Limit is back", leading: title)
        }
        let percent = "\(Int((remaining * 100).rounded()))%"
        return HUDEvent(kind: .limit, symbol: reason == .runsOut ? "gauge.with.dots.needle.0percent" : "clock.arrow.circlepath",
                        tint: reason == .runsOut ? Theme.orange : Theme.violet, level: nil,
                        text: "\(percent) \(reason == .runsOut ? "left" : "unused")", leading: title)
    }
}

/// Warns once per limit window.
struct LimitAlerts {
    private struct Key: Hashable {
        var source: AgentSource
        var window: AgentLimitWindow
        var reason: LimitAlert.Reason
    }

    private var warned: [Key: Date] = [:]
    /// Windows with nothing left, and when they start again. Logs may say no more until then.
    private var used: [Key: Date] = [:]
    /// After a night's sleep it is no news.
    private static let fresh: TimeInterval = 3_600

    /// One at a time, so two warnings never replace each other on screen.
    mutating func next(limits: [AgentSource: AgentLimits], sources: [AgentSource], now: Date) -> LimitAlert? {
        for source in sources {
            for window in AgentLimitWindow.allCases {
                guard let limit = limits[source]?[window], !limit.isExpired(at: now) else { continue }
                used[Key(source: source, window: window, reason: .back)] = limit.remaining == 0 ? limit.resetsAt : nil
            }
            let back = used.filter { $0.key.source == source && $0.value <= now }
            back.keys.forEach { used[$0] = nil }
            // Five hours are of no use while the week is used up.
            if back.values.contains(where: { now.timeIntervalSince($0) < Self.fresh }), !used.keys.contains(where: { $0.source == source }) {
                return LimitAlert(source: source, reason: .back, remaining: 1)
            }
            for window in AgentLimitWindow.allCases {
                guard let limit = limits[source]?[window], !limit.isExpired(at: now) else { continue }
                // Early in a window the pace says little.
                if limit.remaining <= 0.5, limit.projectedRunout(at: now, in: window) != nil,
                   mark(Key(source: source, window: window, reason: .runsOut), limit) {
                    return LimitAlert(source: source, reason: .runsOut, remaining: limit.remaining)
                }
                if window == .weekly, limit.resetsSoonWithMostUnused(at: now),
                   mark(Key(source: source, window: window, reason: .unused), limit) {
                    return LimitAlert(source: source, reason: .unused, remaining: limit.remaining)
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
