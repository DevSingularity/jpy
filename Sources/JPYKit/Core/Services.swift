import SwiftUI

/// Everything the app owns, wired in one place.
@MainActor
final class Services {
    let preferences: Preferences
    let isDemo: Bool
    let state = NotchState()
    let hud = HUDCenter()
    let calendar: CalendarModel
    let weather: WeatherModel
    let timer: TimerModel
    let shelf: ShelfModel
    let agents: AgentsModel
    let system: SystemModel
    let mirror: MirrorModel
    let hardware: HardwareMonitor

    init(preferences: Preferences, isDemo: Bool = false) {
        self.preferences = preferences
        self.isDemo = isDemo
        calendar = CalendarModel(preferences: preferences)
        weather = WeatherModel(preferences: preferences)
        timer = TimerModel(preferences: preferences)
        shelf = ShelfModel()
        agents = AgentsModel()
        system = SystemModel()
        mirror = MirrorModel()
        hardware = HardwareMonitor(hud: hud, preferences: preferences)
    }

    func model(for activity: ActivityID) -> any ActivityModel {
        switch activity {
        case .calendar: calendar
        case .weather: weather
        case .timer: timer
        case .shelf: shelf
        case .agents: agents
        case .system: system
        case .mirror: mirror
        }
    }

    @ViewBuilder
    func view(for activity: ActivityID, size: ActivitySize) -> some View {
        switch activity {
        case .calendar: CalendarView(model: calendar, size: size)
        case .weather: WeatherView(model: weather, size: size)
        case .timer: TimerView(model: timer, size: size)
        case .shelf: ShelfView(model: shelf, state: state, size: size)
        case .agents: AgentsView(model: agents, size: size)
        case .system: SystemView(model: system, size: size)
        case .mirror: MirrorView(model: mirror, size: size)
        }
    }

    var compactItems: [CompactItem] {
        preferences.values.compactOrder.compactMap { model(for: $0).compact }
    }

    func start() {
        ActivityID.allCases.forEach { model(for: $0).start() }
        hardware.start()
    }

    func loadDemo() {
        ActivityID.allCases.forEach { model(for: $0).loadDemo() }
        hardware.loadDemo()
    }
}
