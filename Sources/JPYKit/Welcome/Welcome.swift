import Foundation

enum Welcome {
    /// False from the moment the window opens, true once it closes. Quitting halfway leaves it false.
    static let seenKey = "hasSeenWelcome"

    /// For someone new, or someone who quit halfway. Saved preferences alone mean jpy was here before, even from a version without a welcome.
    static func isDue(hasSeen: Bool?, savedPreferences: Data?) -> Bool { hasSeen.map { !$0 } ?? (savedPreferences == nil) }
}

enum WelcomeStep: Int, CaseIterable, Identifiable {
    case hello, choose, permissions, open

    var id: Int { rawValue }
    var previous: WelcomeStep? { WelcomeStep(rawValue: rawValue - 1) }
    var next: WelcomeStep? { WelcomeStep(rawValue: rawValue + 1) }
    /// The panel is open while there is something to look at in it.
    var opensIsland: Bool { self == .hello || self == .choose }
}

/// A reason to use jpy, with the components that serve it. Two needs can share a component.
enum WelcomeNeed: String, CaseIterable, Identifiable {
    case day, calls, zones, focus, code, camera, clipboard, mac

    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: "Plan my day"
        case .calls: "Join calls on time"
        case .zones: "Work with people in other time zones"
        case .focus: "Study or focus"
        case .code: "Code with Codex or Claude Code"
        case .camera: "Speak on camera"
        case .clipboard: "Copy, capture and move files"
        case .mac: "Keep an eye on my Mac"
        }
    }

    var components: [ActivityID] {
        switch self {
        case .day: [.calendar, .tasks, .weather]
        case .calls: [.calendar, .tools, .mirror]
        case .zones: [.clocks]
        case .focus: [.timer, .tasks, .notes]
        case .code: [.agents, .pulls, .clipboard, .windows]
        case .camera: [.prompter, .mirror]
        case .clipboard: [.clipboard, .shelf, .capture]
        case .mac: [.system, .devices, .tools, .windows, .script]
        }
    }
}
