import Observation
import SwiftUI

struct BatteryStatus: Equatable {
    var level: Double
    var isCharging: Bool
}

/// Watches volume, brightness and power, and reports changes to the HUD.
@MainActor @Observable
final class HardwareMonitor {
    private(set) var battery: BatteryStatus?
    private let hud: HUDCenter
    private let preferences: Preferences

    init(hud: HUDCenter, preferences: Preferences) {
        self.hud = hud
        self.preferences = preferences
    }

    func start() {}
    func loadDemo() { battery = BatteryStatus(level: 0.8, isCharging: false) }

    static let demoEvents: [(String, HUDEvent)] = [
        ("volume", HUDEvent(kind: .volume, symbol: "speaker.wave.2.fill", tint: Theme.primary, level: 0.44, text: "44")),
        ("brightness", HUDEvent(kind: .brightness, symbol: "sun.max.fill", tint: Theme.yellow, level: 0.63, text: "63")),
        ("power", HUDEvent(kind: .power, symbol: "bolt.fill", tint: Theme.green, level: nil, text: "82%")),
    ]
}
