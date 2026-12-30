import Foundation
import Observation

@MainActor @Observable
final class WeatherModel: ActivityModel {
    private struct Cached {
        var forecast: Forecast
        var fetchedAt: Date
    }

    private static let refreshInterval: TimeInterval = 15 * 60
    private static let defaultPlace = Place.local
    private let preferences: Preferences
    private var cache: [String: Cached] = [:]
    private(set) var isDemo = false
    private var demoIndex = 0
    private(set) var isRefreshing = false
    private var failedPlaces: Set<String> = []
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isObserving = false
    @ObservationIgnored private var requestedPlaceID: String?

    @ObservationIgnored var openSettings: (() -> Void)?

    init(preferences: Preferences) { self.preferences = preferences }

    var compact: CompactItem? { nil }
    var places: [Place] {
        if isDemo { return Self.demoPlaces }
        let saved = preferences.values.places
        return saved.isEmpty ? [Self.defaultPlace] : saved
    }

    var placeIndex: Int {
        min(max(isDemo ? demoIndex : preferences.values.placeIndex, 0), places.count - 1)
    }

    var place: Place { places[placeIndex] }
    /// Nobody chose it. It is the city the time zone is named after, which can be far away.
    var isGuess: Bool { !isDemo && preferences.values.places == [.local] }
    var unit: TemperatureUnit { isDemo ? .celsius : preferences.values.temperatureUnit }
    var forecast: Forecast? { cache[place.id]?.forecast }
    var forecastTime: Date { isDemo ? Self.demoTime : .now }
    var refreshFailed: Bool { failedPlaces.contains(place.id) }

    func start() {
        guard !isDemo, !isObserving else { return }
        isObserving = true
        observePlace()
    }

    func setVisible(_ visible: Bool) {
        guard !isDemo, isVisible != visible else { return }
        isVisible = visible
        if visible {
            start()
            refreshIfNeeded()
        } else {
            refreshTask?.cancel()
            refreshTask = nil
            isRefreshing = false
        }
    }

    func selectPlace(_ choice: Place) {
        guard let index = places.firstIndex(where: { $0.id == choice.id }) else { return }
        if isDemo { demoIndex = index } else { preferences.values.placeIndex = index }
    }

    func addPlace(_ choice: Place) {
        guard !isDemo else { return }
        if places.contains(where: { $0.id == choice.id }) {
            selectPlace(choice)
            return
        }
        let saved = places + [choice]
        var values = preferences.values
        values.places = saved
        values.placeIndex = saved.count - 1
        preferences.values = values
    }

    func removePlace(_ choice: Place) {
        guard !isDemo, places.count > 1 else { return }
        let saved = places.filter { $0.id != choice.id }
        guard !saved.isEmpty else { return }
        let index = saved.firstIndex(where: { $0.id == place.id }) ?? min(placeIndex, saved.count - 1)
        var values = preferences.values
        values.places = saved
        values.placeIndex = index
        preferences.values = values
        cache.removeValue(forKey: choice.id)
        failedPlaces.remove(choice.id)
    }

    func refresh() {
        guard isVisible, !isDemo else { return }
        refreshIfNeeded(force: true)
    }

    private func observePlace() {
        withObservationTracking { _ = place.id } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, !self.isDemo else { return }
                if self.isVisible, self.requestedPlaceID != self.place.id { self.refreshIfNeeded() }
                self.observePlace()
            }
        }
    }

    private func refreshIfNeeded(force: Bool = false) {
        let location = place
        requestedPlaceID = location.id
        refreshTask?.cancel()
        let timeLeft = cache[location.id].map { $0.fetchedAt.timeIntervalSinceNow + Self.refreshInterval } ?? 0
        let delay = force || refreshFailed ? 0 : max(0, timeLeft)
        isRefreshing = delay == 0
        refreshTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, self?.place.id == location.id else { return }
            self?.isRefreshing = true
            do {
                let report = try await OpenMeteo.forecast(for: location)
                guard !Task.isCancelled, let self, place.id == location.id else { return }
                cache[location.id] = Cached(forecast: report, fetchedAt: .now)
                failedPlaces.remove(location.id)
                refreshIfNeeded()
            } catch {
                guard !Task.isCancelled, let self, place.id == location.id else { return }
                isRefreshing = false
                failedPlaces.insert(location.id)
            }
        }
    }

    func loadDemo() {
        setVisible(false)
        isDemo = true
        failedPlaces = []
        demoIndex = 0
        for (index, location) in Self.demoPlaces.enumerated() {
            let time = Self.demoTime.timeIntervalSince1970
            let second = index == 1
            let temperatures: [Double?] = second ? [12, 11, 10, 10, 9, 9, 8, 8] : [17, 18, 19, 19, 18, 17, 16, 15]
            let codes: [Int?] = second ? [3, 3, 61, 61, 3, 2, 2, 0] : [2, 1, 0, 0, 1, 2, 2, 3]
            let forecast = Forecast(timezone: second ? "Europe/Copenhagen" : "America/Los_Angeles", utcOffsetSeconds: 0,
                                    current: .init(time: time, temperature: second ? 12 : 17, apparentTemperature: second ? 10 : 16,
                                                   weatherCode: second ? 3 : 2, isDay: second ? 0 : 1, windSpeed: second ? 19 : 14),
                                    hourly: .init(time: (1...8).map { time - 600 + Double($0) * 3600 },
                                                  temperature: temperatures, weatherCode: codes,
                                                  isDay: second ? [0, 0, 0, 0, 0, 0, 0, 0] : [1, 1, 1, 1, 1, 1, 1, 1]),
                                    daily: .init(low: [second ? 8 : 13], high: [second ? 14 : 19]))
            cache[location.id] = Cached(forecast: forecast, fetchedAt: Self.demoTime)
        }
    }

    private static let demoTime = Date(timeIntervalSince1970: 1_749_837_000)
    private static let demoPlaces = [
        Place.sanFrancisco,
        Place(name: "Copenhagen", region: "Denmark", latitude: 55.6761, longitude: 12.5683),
    ]
}
