import Foundation
import Observation

struct Page: Codable, Identifiable, Equatable {
    var id = UUID()
    var left: ActivityID
    var right: ActivityID?
}

enum TemperatureUnit: String, Codable, CaseIterable {
    case celsius, fahrenheit
}

struct Place: Codable, Equatable, Identifiable {
    var name: String
    var region: String
    var latitude: Double
    var longitude: Double
    var id: String { "\(latitude),\(longitude)" }
}

struct PreferenceValues: Codable, Equatable {
    var pages: [Page] = [
        Page(left: .calendar, right: .weather),
        Page(left: .timer, right: .system),
        Page(left: .agents, right: nil),
        Page(left: .shelf, right: .mirror),
    ]
    var pinned: [ActivityID] = [.shelf, .timer, .system, .agents]
    /// Order in which running activities claim the closed notch.
    var compactOrder: [ActivityID] = [.timer, .agents, .calendar]
    var opensOnHover = true
    var hoverDelay = 0.12
    /// Added to the hardware notch height.
    var notchHeightAdjustment = 0.0
    /// Height of the drawn island on displays without a notch.
    var flatHeight = 30.0
    var showsHUD = true
    /// Handles the media keys itself so the system overlay stays hidden. Needs Accessibility.
    var replacesSystemHUD = false
    var showsChargingHUD = true
    var places: [Place] = [Place(name: "San Francisco", region: "California", latitude: 37.7749, longitude: -122.4194)]
    var placeIndex = 0
    var temperatureUnit: TemperatureUnit = Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    var hiddenCalendars: Set<String> = []
    var timerSound = true
}

@MainActor @Observable
final class Preferences {
    var values: PreferenceValues { didSet { if values != oldValue { save() } } }

    @ObservationIgnored private let defaults: UserDefaults?
    private static let key = "preferences"

    /// Pass nil to keep everything in memory.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        values = Self.decode(defaults?.data(forKey: Self.key))
    }

    private func save() {
        guard let defaults, let data = try? JSONEncoder().encode(values) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// Lays saved keys over the defaults so adding a preference never resets the others.
    nonisolated static func decode(_ data: Data?) -> PreferenceValues {
        let fallback = PreferenceValues()
        guard let data,
              let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let base = try? JSONEncoder().encode(fallback),
              var merged = try? JSONSerialization.jsonObject(with: base) as? [String: Any]
        else { return fallback }
        merged.merge(saved) { _, new in new }
        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged),
              var values = try? JSONDecoder().decode(PreferenceValues.self, from: mergedData)
        else { return fallback }
        if values.pages.isEmpty { values.pages = fallback.pages }
        return values
    }
}
