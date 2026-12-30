import Foundation

struct HUDOptions: Codable, Equatable {
    var showsLevels = false
    var volume = true
    var brightness = true
    var keyboardLight = false
    var headphones = false
    var lowBattery = false
    var batteryThreshold = 20
    var duration: HUDDuration = .standard
    var style: HUDStyle = .bar

    var threshold: Double { Double(min(max(batteryThreshold, 5), 50)) / 100 }
}

extension PreferenceValues {
    var showsLevels: Bool { showsHUD && hudOptions.showsLevels }

    var replacesSystemAlerts: Bool {
        get { showsLevels && replacesSystemHUD && (hudOptions.volume || hudOptions.brightness) }
        set {
            replacesSystemHUD = newValue
            if newValue {
                (showsHUD, hudOptions.showsLevels) = (true, true)
                if !hudOptions.volume && !hudOptions.brightness { hudOptions.volume = true }
            }
        }
    }
}

enum HUDDuration: String, CaseIterable, Codable {
    case short, standard, long

    var title: String {
        switch self {
        case .short: "Short"
        case .standard: "Standard"
        case .long: "Long"
        }
    }

    var seconds: Double {
        switch self {
        case .short: 0.9
        case .standard: 1.6
        case .long: 3
        }
    }
}

enum HUDStyle: String, CaseIterable, Codable {
    case bar, number
    var title: String { self == .bar ? "Bar and number" : "Number only" }

    func apply(to event: HUDEvent) -> HUDEvent {
        guard self == .number else { return event }
        var event = event
        event.level = nil
        return event
    }
}
