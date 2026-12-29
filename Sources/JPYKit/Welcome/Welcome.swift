import Foundation

enum Welcome {
    /// Store true under this key once the window closes, however it closes.
    static let seenKey = "hasSeenWelcome"

    /// Only for someone new. Saved preferences mean jpy was here before, even from a version without a welcome.
    static func isDue(hasSeen: Bool, savedPreferences: Data?) -> Bool { !hasSeen && savedPreferences == nil }
}

enum WelcomeStep: Int, CaseIterable, Identifiable {
    case hello, choose, permissions, open

    var id: Int { rawValue }
    var previous: WelcomeStep? { WelcomeStep(rawValue: rawValue - 1) }
    var next: WelcomeStep? { WelcomeStep(rawValue: rawValue + 1) }
    /// The panel is open while there is something to look at in it.
    var opensIsland: Bool { self == .hello || self == .choose }
}

/// A reason to use jpy, with the components that serve it. No component is in two, so ticking one never half ticks another.
enum WelcomeNeed: String, CaseIterable, Identifiable {
    case day, clipboard, zones, mac, code, camera

    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: "Plan my day"
        case .clipboard: "Replace my clipboard manager"
        case .zones: "Work with people in other time zones"
        case .mac: "Keep an eye on my Mac"
        case .code: "Code with agents"
        case .camera: "Speak on camera"
        }
    }

    var components: [ActivityID] {
        switch self {
        case .day: [.calendar, .tasks, .weather, .timer]
        case .clipboard: [.clipboard, .shelf, .notes]
        case .zones: [.clocks]
        case .mac: [.system, .devices, .tools, .windows]
        case .code: [.agents]
        case .camera: [.prompter, .mirror]
        }
    }
}
