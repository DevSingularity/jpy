import SwiftUI

enum ActivityID: String, CaseIterable, Codable, Identifiable {
    case calendar, weather, timer, shelf, agents, system, mirror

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
        }
    }

    var tint: Color {
        switch self {
        case .calendar: Theme.red
        case .weather: Theme.cyan
        case .timer: Theme.orange
        case .shelf: Theme.blue
        case .agents: Theme.violet
        case .system: Theme.green
        case .mirror: Theme.primary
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
}

@MainActor
protocol ActivityModel: AnyObject {
    /// nil when there is nothing worth showing in the closed notch.
    var compact: CompactItem? { get }
    /// Called once at launch. Keep it cheap and never prompt for permission here.
    func start()
    /// Called when the activity's view appears or disappears. Sample only while visible.
    func setVisible(_ visible: Bool)
    /// Fills the model with fixed sample data. No timers, network, disk or permissions.
    func loadDemo()
}
