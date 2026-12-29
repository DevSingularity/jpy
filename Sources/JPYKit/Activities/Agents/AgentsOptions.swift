import Foundation

struct AgentsOptions: Codable, Equatable {
    enum Compact: String, CaseIterable, Codable {
        case working, limit, both

        var title: String {
            switch self {
            case .working: "Working tool"
            case .limit: "Limit left"
            case .both: "Tool and limit"
            }
        }

        var needsLimits: Bool { self != .working }
    }

    enum Hero: String, CaseIterable, Codable {
        case limits, tokens

        var title: String { self == .limits ? "Limits" : "Token usage" }
    }

    var tools = AgentTool.allCases
    var compact: Compact = .limit
    var hero: Hero = .limits
    var showsPace = true
    var lowLimitPercent = 15
    var showsProject = true
    var warnsAboutLimits = true
    /// Off until someone sets it up. Everything below needs it.
    var followsSessions = false
    var opensOnSessions = true
    var showsWaiting = true
    var announcesFinish = true
    var playsSound = false
    /// How long a question can be answered in the notch before only the terminal asks. 0 never answers here.
    var answerSeconds = 20
    /// Whoever looks at the terminal gets the question there without delay.
    var leavesFrontTerminal = true

    static let answerChoices = [0, 10, 20, 30, 60]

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
