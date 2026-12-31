import Foundation

/// What has to be there before a component works.
struct ComponentNeed: Equatable {
    var text: String
    /// When macOS asks for it. No component asks by being opened.
    var question: String?
}

extension ActivityID {
    /// nil when it works right away.
    var need: ComponentNeed? {
        switch self {
        case .calendar: ComponentNeed(text: "Needs access to your calendars.", question: "macOS asks when you press Allow calendar access.")
        case .tasks: ComponentNeed(text: "Needs \(connectors.map(\.title).spokenList(.or)).", question: "macOS asks when you press Use Reminders.")
        case .mirror: ComponentNeed(text: "Needs the camera.", question: "macOS asks when you press Start.")
        case .windows: ComponentNeed(text: "Needs \(AppAccess.system.name).", question: "macOS asks when you press Allow access.")
        case .prompter: ComponentNeed(text: "Needs the microphone only to move with your voice.", question: "macOS asks when you choose that.")
        case .weather: ComponentNeed(text: "Needs the internet.")
        case .pulls: ComponentNeed(text: "Needs a GitHub token, or the login of GitHub CLI.")
        case .agents: ComponentNeed(text: "Needs Codex or Claude Code on this Mac. For waiting sessions, also a switch in Settings.")
        case .script: ComponentNeed(text: "Needs a command of your own.")
        case .clipboard: ComponentNeed(text: "Needs \(AppAccess.system.name) only to paste for you.")
        case .tools: ComponentNeed(text: "Needs \(AppAccess.system.name) only to lock the keyboard.", question: "macOS asks when you press Allow access.")
        case .devices: ComponentNeed(text: "Needs Bluetooth access only to connect headphones.", question: "macOS asks when you press Connect.")
        case .system: ComponentNeed(text: "Needs the internet only for the speed test.")
        case .timer: ComponentNeed(text: "Needs calendar access only to keep focus rounds there.", question: "macOS asks when you switch that on in Settings.")
        case .capture: ComponentNeed(text: "Needs \(CaptureAccess.name).", question: "macOS asks the first time you capture.")
        case .shelf, .notes, .clocks, .countdown: nil
        }
    }
}

extension PreferenceValues {
    /// Such as "On page 2, while closed". nil when it is not in use.
    func whereabouts(of activity: ActivityID) -> String? {
        let page = pages.firstIndex { $0.left == activity || $0.right == activity }.map { "on page \($0 + 1)" }
        let places = [page, pinned.contains(activity) ? "in the header" : nil, compactOrder.contains(activity) ? "while closed" : nil].compactMap { $0 }.joined(separator: ", ")
        return places.isEmpty ? nil : places.prefix(1).uppercased() + places.dropFirst()
    }
}
