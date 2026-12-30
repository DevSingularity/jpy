import Foundation

struct AgentsOptions: Codable, Equatable {
    enum Compact: String, CaseIterable, Codable {
        case working, limit, both, sessions

        var title: String {
            switch self {
            case .working: "Working tool"
            case .limit: "Limit left"
            case .both: "Tool and limit"
            case .sessions: "Working sessions"
            }
        }

        var needsLimits: Bool { self == .limit || self == .both }
    }

    enum Hero: String, CaseIterable, Codable {
        case limits, tokens, sessions

        var title: String {
            switch self {
            case .limits: "Limits"
            case .tokens: "Token usage"
            case .sessions: "Recent sessions"
            }
        }
    }

    enum Chart: String, CaseIterable, Codable {
        case days, projects

        var title: String { self == .days ? "Tokens by day" : "Share of each project" }
    }

    var tools = AgentTool.allCases
    var compact: Compact = .limit
    var hero: Hero = .limits
    var chart = Chart.days
    var showsPace = true
    var lowLimitPercent = 15
    var showsProject = true
    var warnsAboutLimits = true
    var saysWhenDone = false

    var orderedTools: [AgentTool] {
        var seen: Set<AgentTool> = []
        let unique = tools.filter { seen.insert($0).inserted }
        return unique.isEmpty ? [.codex] : unique
    }

    mutating func setShown(_ tool: AgentTool, _ shown: Bool) {
        var order = orderedTools
        if shown {
            guard !order.contains(tool) else { return }
            order.append(tool)
        } else {
            guard order.count > 1 else { return }
            order.removeAll { $0 == tool }
        }
        tools = order
    }

    mutating func moveFirst(_ tool: AgentTool) {
        guard orderedTools.contains(tool) else { return }
        tools = [tool] + orderedTools.filter { $0 != tool }
    }

    func isLow(_ limit: AgentLimit) -> Bool {
        guard lowLimitPercent > 0 else { return false }
        return Int((limit.remaining * 100).rounded()) <= lowLimitPercent
    }
}
