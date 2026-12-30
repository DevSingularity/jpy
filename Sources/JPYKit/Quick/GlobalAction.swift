import Foundation

/// Does something at once instead of opening something. The same four are Search commands and optional global shortcuts.
enum GlobalAction: String, Codable, CaseIterable, Identifiable {
    case join, microphone, script, focus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .join: "Join the next call"
        case .microphone: "Mute or unmute the microphone"
        case .script: "Play or pause the script"
        case .focus: "Start or stop a focus round"
        }
    }

    var summary: String {
        switch self {
        case .join: "The call that is on, or the next one within an hour."
        case .microphone: "The one macOS uses now. The notch says which it is."
        case .script: "Opens Teleprompter if you do not see it."
        case .focus: "Uses the focus length you set in Timer. Replaces a timer that is running."
        }
    }

    var activity: ActivityID {
        switch self {
        case .join: .calendar
        case .microphone: .tools
        case .script: .prompter
        case .focus: .timer
        }
    }

    var symbol: String {
        switch self {
        case .join: "video.fill"
        case .microphone: "mic.fill"
        case .script: "playpause.fill"
        case .focus: "timer"
        }
    }

    var aliases: [String] {
        switch self {
        case .join: ["Join call", "Join meeting", "Next meeting"]
        case .microphone: ["Mute", "Unmute", "Mic", "Mute microphone", "Unmute microphone"]
        case .script: ["Play", "Pause", "Play script", "Pause script", "Play teleprompter", "Pause teleprompter"]
        case .focus: ["Focus", "Start focus", "Stop focus", "Focus session", "Start a focus session", "Pomodoro"]
        }
    }
}
