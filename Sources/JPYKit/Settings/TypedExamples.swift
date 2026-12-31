import SwiftUI

extension ActivityID {
    /// What Search understands about this component, ready to type.
    var typed: [String] {
        switch self {
        case .timer: ["timer 10 pasta", "focus 25 on the report"]
        case .calendar: ["join call", "event lunch 1pm tomorrow"]
        case .prompter: ["play script"]
        case .tasks: ["task call Sam tomorrow"]
        case .notes: ["note buy milk"]
        case .clocks: ["3pm london in tokyo", "time in tokyo"]
        case .countdown: ["days until 25 december"]
        case .system: ["speed test"]
        case .devices: ["connect headphones"]
        case .tools: ["awake until 6pm", "mute"]
        case .capture: ["grab text", "screenshot"]
        default: []
        }
    }
}

/// One line on a component's page, for people who never think of typing it.
struct TypedExamples: View {
    let activity: ActivityID
    let shortcut: HotKey?

    var body: some View {
        if !activity.typed.isEmpty {
            LabeledContent(shortcut.map { "Type in Search, \($0.label)" } ?? "Type in Search") {
                Text(activity.typed.map { "“\($0)”" }.formatted(.list(type: .or))).textSelection(.enabled)
            }
        }
    }
}
