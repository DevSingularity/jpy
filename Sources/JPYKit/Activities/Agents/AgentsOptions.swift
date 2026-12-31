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
    /// Empty for a tool that is where it usually is.
    var accounts: [AgentAccount] = []
    var compact: Compact = .limit
    var hero: Hero = .limits
    var chart = Chart.days
    var showsPace = true
    var lowLimitPercent = 15
    var showsProject = true
    var warnsAboutLimits = true
    var saysWhenDone = false
    /// Off until someone sets it up. The two below need it.
    var followsSessions = false
    var showsWaiting = true
    var playsSound = false

    var orderedTools: [AgentTool] {
        var seen: Set<AgentTool> = []
        let unique = tools.filter { seen.insert($0).inserted }
        return unique.isEmpty ? [.codex] : unique
    }

    /// What is read and shown, in order.
    var sources: [AgentSource] { orderedTools.flatMap(sources) }

    func sources(of tool: AgentTool) -> [AgentSource] {
        let chosen = accounts.filter { $0.tool == tool }.map(\.source)
        return chosen.isEmpty ? [AgentSource(tool: tool)] : chosen
    }

    func title(of source: AgentSource) -> String {
        let name = accounts.first { $0.source == source }.map { UntrustedText.name($0.name, limit: AgentAccount.nameLimit) } ?? ""
        return name.isEmpty ? source.tool.title : name
    }

    /// The usual folder stays as an account of its own while there is one.
    mutating func addFolder(_ url: URL, for tool: AgentTool, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let url = url.standardizedFileURL, usual = home.appending(path: tool.usualFolder).standardizedFileURL
        // People may pick the folder inside, because that one has the sessions.
        let folder = url.lastPathComponent == tool.sessionsFolder ? url.deletingLastPathComponent().standardizedFileURL : url
        let isUsual = folder.path == usual.path
        if !isUsual, !accounts.contains(where: { $0.tool == tool }), FileManager.default.fileExists(atPath: usual.appending(path: tool.sessionsFolder).path) {
            accounts.append(AgentAccount(tool: tool))
        }
        let account = AgentAccount(tool: tool, folder: isUsual ? nil : folder.path, name: isUsual ? "" : Self.name(for: folder, tool: tool))
        if !accounts.contains(where: { $0.source == account.source }) { accounts.append(account) }
    }

    /// ".claude-work" is "Work".
    private static func name(for folder: URL, tool: AgentTool) -> String {
        let words = folder.lastPathComponent.split { !$0.isLetter && !$0.isNumber }.filter { $0.lowercased() != tool.rawValue }
        let name = words.joined(separator: " ").prefix(AgentAccount.nameLimit)
        return name.prefix(1).uppercased() + name.dropFirst()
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
