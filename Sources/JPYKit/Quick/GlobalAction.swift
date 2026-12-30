import Foundation

/// Does something at once instead of opening something. The same ones are Search commands and optional global shortcuts.
enum GlobalAction: String, Codable, CaseIterable, Identifiable {
    case join, microphone, script, focus, darkMode, desktopIcons, today, lockKeyboard, speedTest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .join: "Join the next call"
        case .microphone: "Mute or unmute the microphone"
        case .script: "Play or pause the script"
        case .focus: "Start or stop a focus round"
        case .darkMode: "Switch dark mode"
        case .desktopIcons: "Hide or show desktop icons"
        case .lockKeyboard: "Lock the keyboard to clean it"
        case .speedTest: "Test the internet speed"
        case .today: "Open today's note"
        }
    }

    var summary: String {
        switch self {
        case .join: "The call that is on, or the next one within an hour."
        case .microphone: "The one macOS uses now. The notch says which it is."
        case .script: "Opens Teleprompter if you do not see it."
        case .focus: "Uses the focus length you set in Timer. Replaces a timer that is running."
        case .darkMode: "From light to dark for the whole Mac, or back."
        case .today: "Starts it when there is none yet. You choose how it is named in the settings of Notes."
        case .desktopIcons: "For a clean desktop before you share your screen. Your files stay where they are."
        case .speedTest: "Download, upload and response. \(SpeedTest.notice)"
        case .lockKeyboard: "For a minute. The mouse still works, and a click on Unlock beside the camera ends it."
        }
    }

    var activity: ActivityID {
        switch self {
        case .join: .calendar
        case .microphone, .darkMode, .desktopIcons, .lockKeyboard: .tools
        case .speedTest: .system
        case .script: .prompter
        case .focus: .timer
        case .today: .notes
        }
    }

    var symbol: String {
        switch self {
        case .join: "video.fill"
        case .microphone: "mic.fill"
        case .script: "playpause.fill"
        case .focus: "timer"
        case .darkMode: SwitchLabels.darkMode.symbol
        case .desktopIcons: SwitchLabels.desktopIcons.symbol
        case .lockKeyboard: "keyboard.fill"
        case .speedTest: SpeedView.symbol
        case .today: "calendar"
        }
    }

    var aliases: [String] {
        switch self {
        case .join: ["Join call", "Join meeting", "Next meeting"]
        case .microphone: ["Mute", "Unmute", "Mic", "Mute microphone", "Unmute microphone"]
        case .script: ["Play", "Pause", "Play script", "Pause script", "Play teleprompter", "Pause teleprompter"]
        case .focus: ["Focus", "Start focus", "Stop focus", "Focus session", "Start a focus session", "Pomodoro"]
        case .darkMode: ["Dark mode", "Light mode", "Dark", "Appearance"]
        case .today: ["Today's note", "Daily note", "Todays note", "Journal"]
        case .desktopIcons: ["Hide desktop", "Hide desktop icons", "Show desktop icons", "Clean desktop"]
        case .speedTest: ["Speed test", "Speedtest", "Network test", "Connection speed", "Bandwidth"]
        case .lockKeyboard: ["Lock keyboard", "Clean keyboard", "Clean the keyboard", "Keyboard lock", "Disable keyboard"]
        }
    }
}
