import SwiftUI

enum ActivityID: String, CaseIterable, Codable, Identifiable {
    case calendar, weather, timer, shelf, agents, system, mirror
    case tasks, pulls, clipboard, notes, clocks, tools, windows, prompter, script, devices, countdown, capture

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calendar: "Calendar"
        case .weather: "Weather"
        case .timer: "Timer"
        case .shelf: "Shelf"
        case .agents: "Agents"
        case .system: "System"
        case .mirror: "Mirror"
        case .tasks: "Tasks"
        case .pulls: "Pull requests"
        case .clipboard: "Clipboard"
        case .notes: "Notes"
        case .clocks: "Clocks"
        case .tools: "Tools"
        case .windows: "Windows"
        case .prompter: "Teleprompter"
        case .script: "Script"
        case .devices: "Devices"
        case .countdown: "Countdowns"
        case .capture: "Capture"
        }
    }

    var symbol: String {
        switch self {
        case .calendar: "calendar"
        case .weather: "cloud.sun.fill"
        case .timer: "stopwatch.fill"
        case .shelf: "tray.fill"
        case .agents: "terminal.fill"
        case .system: "waveform.path.ecg"
        case .mirror: "web.camera.fill"
        case .tasks: "checklist"
        case .pulls: "arrow.triangle.pull"
        case .clipboard: "doc.on.clipboard.fill"
        case .notes: "note.text"
        case .clocks: "globe"
        case .tools: "wrench.and.screwdriver.fill"
        case .windows: "macwindow.on.rectangle"
        case .prompter: "text.alignleft"
        case .script: "curlybraces"
        case .devices: "headphones"
        case .countdown: "flag.checkered"
        case .capture: "text.viewfinder"
        }
    }

    /// The one it came with. nil for those that are white by design.
    var hue: Hue? {
        switch self {
        case .calendar: .red
        case .weather: .cyan
        case .timer: .orange
        case .shelf: .blue
        case .agents: .violet
        case .system: .green
        case .mirror, .prompter: nil
        case .tasks: .blue
        case .pulls: .green
        case .clipboard: .cyan
        case .notes: .yellow
        case .clocks: .violet
        case .tools: .orange
        case .windows: .blue
        case .script: .brand
        case .devices: .green
        case .countdown: .yellow
        case .capture: .cyan
        }
    }

    /// The same everywhere, also outside the component. `Theme` has the rules.
    var tint: Color { hue == nil ? Theme.primary : Color(Signal(kind: .identity(self))) }
}

extension ActivityID {
    enum Category: String, CaseIterable, Identifiable {
        case day = "Your day", work = "Work", mac = "Your Mac"
        var id: String { rawValue }
    }

    var category: Category {
        switch self {
        case .calendar, .weather, .timer, .tasks, .clocks, .notes, .countdown: .day
        case .agents, .pulls, .script, .prompter: .work
        case .shelf, .system, .mirror, .clipboard, .tools, .windows, .devices, .capture: .mac
        }
    }

    var summary: String {
        switch self {
        case .calendar: "Your week, the next event and a button to join the call."
        case .weather: "Now and the coming hours, for any city."
        case .timer: "Timer, stopwatch and focus rounds that stay in sight."
        case .shelf: "Park files, links and text, then drag them out."
        case .agents: "Codex and Claude Code limits and daily tokens."
        case .system: "What uses your CPU, memory, energy, disk and network."
        case .mirror: "A quick look through your camera."
        case .tasks: "Today's list. Tick things off without opening an app."
        case .pulls: "Reviews waiting for you, and whether your checks pass."
        case .clipboard: "Recent copies, kept on this Mac only."
        case .notes: "Quick notes and checklists that are always there."
        case .clocks: "Two places beside the camera, and a planner to find a time that suits both."
        case .tools: "Keep awake, pick a colour, mute the microphone, eject disks."
        case .windows: "Snap the front window to a half, a quarter or the whole screen."
        case .prompter: "Your script right under the camera, at your pace."
        case .script: "The output of your own command."
        case .devices: "Battery of your headphones, mouse and keyboard."
        case .countdown: "Days until the dates you look forward to."
        case .capture: "Grab text, codes and pictures from anywhere on screen."
        }
    }

    /// Services this component can use. It must still explain itself without them.
    var connectors: [ConnectorID] {
        switch self {
        case .calendar: [.googleCalendar, .calendarLink]
        case .tasks: [.reminders, .todoist, .linear]
        case .pulls: [.github]
        default: []
        }
    }
}

extension ActivityID {
    /// Components with something worth a glance beside the camera.
    static let closedChoices: [ActivityID] = [.timer, .agents, .calendar, .clocks, .weather, .system, .tasks, .pulls, .tools, .script, .devices, .countdown]

    /// Something is happening now, so it comes before readings that are always there.
    var isLive: Bool {
        switch self {
        case .timer, .calendar, .tools: true
        default: false
        }
    }
}

/// Half shares a page with another activity. Full has the page to itself.
enum ActivitySize {
    case half, full
}

/// What an activity shows beside the camera while the panel is closed.
struct CompactItem: Equatable {
    var activity: ActivityID
    var symbol: String
    var tint: Color
    /// Keep it short: "24:59", "in 5m".
    var text: String
    /// 0...1 draws a ring instead of the symbol when set.
    var progress: Double?
    /// Replaces the symbol on the left of the camera, as short as `text`.
    var leading: String?
    /// Set when this one needs the person now, such as an agent waiting for an answer.
    var needsAttention = false
    /// For VoiceOver, in place of `leading` and `text`, where those are too short to follow.
    var spoken: String?

    var spokenText: String { spoken ?? [leading, text].compactMap { $0 }.joined(separator: ", ") }
}

@MainActor
protocol ActivityModel: AnyObject {
    /// nil when there is nothing worth showing in the closed notch.
    var compact: CompactItem? { get }
    /// Called when the component is first used, or used again after `stop`. Keep it cheap and never prompt here.
    func start()
    /// Called when the user removes the component. End all background work.
    func stop()
    /// Called when the activity's view appears or disappears. Sample only while visible.
    func setVisible(_ visible: Bool)
    /// Fills the model with fixed sample data. No timers, network, disk or permissions.
    func loadDemo()
    /// One step back with Escape, out of a form or a message. False when there is nothing to leave.
    func escape() -> Bool
}

extension ActivityModel {
    func escape() -> Bool { false }
    func stop() { setVisible(false) }
}
