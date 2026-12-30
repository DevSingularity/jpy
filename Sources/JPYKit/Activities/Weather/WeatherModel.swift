import Foundation
import Observation

enum WeatherList { case places, details }

@MainActor @Observable
final class WeatherModel: ActivityModel {
    private struct Cached {
        var forecast: Forecast
        var fetchedAt: Date
    }

    private static let refreshInterval: TimeInterval = 15 * 60
    private static let closedInterval: TimeInterval = 30 * 60
    private static let defaultPlace = Place.local
    private let preferences: Preferences
    private let fetchForecast: (Place) async throws -> Forecast
    private let fetchClosedForecast: (Place) async throws -> Forecast
    private var cache: [String: Cached] = [:]
    private var closedCache: [String: Cached] = [:]
    private var airCache: [String: (report: AirQuality, fetchedAt: Date)] = [:]
    private(set) var isDemo = false
    private var demoIndex = 0
    private(set) var isRefreshing = false
    /// The list that is open over the forecast.
    var list: WeatherList?
    private var failedPlaces: Set<String> = []
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var airTask: Task<Void, Never>?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var observation: UUID?
    @ObservationIgnored private var requestedPlaceID: String?
    @ObservationIgnored private var requestedFullForecast = false
    @ObservationIgnored private var requestedAirID: String?
    @ObservationIgnored var openSettings: (() -> Void)?

    convenience init(preferences: Preferences) {
        self.init(preferences: preferences, fetchForecast: OpenMeteo.forecast, fetchClosedForecast: OpenMeteo.closedForecast)
    }

    init(preferences: Preferences, fetchForecast: @escaping (Place) async throws -> Forecast,
         fetchClosedForecast: ((Place) async throws -> Forecast)? = nil) {
        self.preferences = preferences
        self.fetchForecast = fetchForecast
        self.fetchClosedForecast = fetchClosedForecast ?? fetchForecast
    }

    var compact: CompactItem? {
        guard showsWhileClosed, let forecast = freshest(for: place.id)?.forecast else { return nil }
        let temperature = unit.format(forecast.current.temperature)
        let chance = options.closed == .temperatureAndRain ? forecast.rainChance(at: forecastTime) : nil
        let umbrella = forecast.umbrella(at: forecastTime)
        return CompactItem(activity: .weather, symbol: umbrella == nil ? forecast.current.condition.symbol : "umbrella.fill", tint: ActivityID.weather.tint,
                           text: chance.map { "\($0)%" } ?? temperature, progress: nil,
                           leading: chance == nil ? nil : temperature,
                           spoken: umbrella.map { _ in [temperature, chance.map { "\($0)% chance of rain" }, "take an umbrella"].compactMap { $0 }.joined(separator: ", ") })
    }
    var places: [Place] {
        if isDemo { return Self.demoPlaces }
        let saved = preferences.values.places
        return saved.isEmpty ? [Self.defaultPlace] : saved
    }

    var placeIndex: Int {
        min(max(isDemo ? demoIndex : preferences.values.placeIndex, 0), places.count - 1)
    }

    var place: Place { places[placeIndex] }
    var isGuess: Bool { !isDemo && places == [.local] && options.placeNames[place.id] == nil }
    var options: WeatherOptions { preferences.values.weatherOptions }
    var unit: TemperatureUnit { preferences.values.temperatureUnit }
    var forecast: Forecast? { cache[place.id]?.forecast }
    var airQuality: AirQuality? { airCache[place.id]?.report }
    var forecastTime: Date { isDemo ? Self.demoTime : .now }
    var advice: WeatherAdvice? { forecast?.advice(at: forecastTime, jacketBelow: options.jacketBelow, unit: unit) }
    var refreshFailed: Bool { failedPlaces.contains(place.id) }
    private var showsWhileClosed: Bool { preferences.values.showsWhileClosed(.weather) }
    private var samplesForecast: Bool { observation != nil && (isVisible || preferences.followsWhileClosed(.weather)) }
    private var samplesAir: Bool { observation != nil && isVisible && options.details.contains(.airQuality) }

    func start() {
        guard !isDemo, observation == nil else { return }
        let token = UUID()
        observation = token
        observePreferences(token)
        syncSampling()
    }

    func stop() {
        observation = nil
        isVisible = false
        list = nil
        syncSampling()
    }

    func escape() -> Bool {
        defer { list = nil }
        return list != nil
    }

    func setVisible(_ visible: Bool) {
        guard !isDemo, isVisible != visible else { return }
        isVisible = visible
        if !visible { list = nil }
        if visible && observation == nil { start() } else { syncSampling(reschedule: true) }
    }

    func displayName(for place: Place) -> String {
        options.placeNames[place.id] ?? place.name
    }

    func setName(_ name: String, for place: Place) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == place.name {
            preferences.values.weatherOptions.placeNames.removeValue(forKey: place.id)
        } else {
            preferences.values.weatherOptions.placeNames[place.id] = name
        }
    }

    func setPeriod(_ period: WeatherPeriod) {
        preferences.values.weatherOptions.period = period
    }

    func movePlace(_ choice: Place, by offset: Int) {
        var saved = places
        guard !isDemo, let index = saved.firstIndex(where: { $0.id == choice.id }),
              saved.indices.contains(index + offset) else { return }
        let selected = place.id
        saved.swapAt(index, index + offset)
        var values = preferences.values
        values.places = saved
        values.placeIndex = saved.firstIndex { $0.id == selected } ?? 0
        preferences.values = values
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
        values.weatherOptions.placeNames.removeValue(forKey: choice.id)
        preferences.values = values
        cache.removeValue(forKey: choice.id)
        closedCache.removeValue(forKey: choice.id)
        airCache.removeValue(forKey: choice.id)
        failedPlaces.remove(choice.id)
    }

    func refresh() {
        guard isVisible, !isDemo else { return }
        refreshIfNeeded(force: true)
        refreshAir(force: true)
    }

    private func observePreferences(_ token: UUID) {
        withObservationTracking { _ = (preferences.values, preferences.isNotchSeen) } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.observation == token else { return }
                self.syncSampling()
                self.observePreferences(token)
            }
        }
    }

    private func syncSampling(reschedule: Bool = false) {
        if samplesForecast {
            if requestedPlaceID != place.id || requestedFullForecast != isVisible || (reschedule && !isRefreshing) {
                refreshIfNeeded()
            }
        } else {
            refreshTask?.cancel()
            refreshTask = nil
            requestedPlaceID = nil
            isRefreshing = false
        }
        refreshAir()
    }

    private func refreshIfNeeded(force: Bool = false, retryAfter: TimeInterval? = nil) {
        let location = place
        let full = isVisible
        requestedPlaceID = location.id
        requestedFullForecast = full
        refreshTask?.cancel()
        let interval = full ? Self.refreshInterval : Self.closedInterval
        let previous = full ? cache[location.id] : freshest(for: location.id)
        let timeLeft = previous.map { $0.fetchedAt.timeIntervalSinceNow + interval } ?? 0
        let delay = retryAfter ?? (force || (full && refreshFailed) ? 0 : max(0, timeLeft))
        isRefreshing = delay == 0
        refreshTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(delay / 10)) }
            guard !Task.isCancelled, self?.samplesForecast == true, self?.place.id == location.id else { return }
            self?.isRefreshing = true
            do {
                guard let fetch = full ? self?.fetchForecast : self?.fetchClosedForecast else { return }
                let report = try await fetch(location)
                guard !Task.isCancelled, let self, samplesForecast, place.id == location.id else { return }
                let entry = Cached(forecast: report, fetchedAt: .now)
                if full {
                    cache[location.id] = entry
                    failedPlaces.remove(location.id)
                } else {
                    closedCache[location.id] = entry
                }
                refreshIfNeeded()
                refreshAir()
            } catch {
                guard !Task.isCancelled, let self, place.id == location.id else { return }
                isRefreshing = false
                if full { failedPlaces.insert(location.id) }
                refreshIfNeeded(retryAfter: isVisible ? Self.refreshInterval : Self.closedInterval)
            }
        }
    }

    private func freshest(for id: String) -> Cached? {
        [cache[id], closedCache[id]].compactMap { $0 }.max { $0.fetchedAt < $1.fetchedAt }
    }

    private func refreshAir(force: Bool = false) {
        guard samplesAir else {
            airTask?.cancel()
            airTask = nil
            requestedAirID = nil
            return
        }
        let location = place
        if requestedAirID != location.id {
            airTask?.cancel()
            airTask = nil
            requestedAirID = location.id
        }
        let fresh = airCache[location.id].map { Date.now.timeIntervalSince($0.fetchedAt) < Self.closedInterval } ?? false
        guard force || (!fresh && airTask == nil) else { return }
        airTask?.cancel()
        airTask = Task { [weak self] in
            let report = try? await OpenMeteo.airQuality(for: location)
            guard !Task.isCancelled, let self, samplesAir, place.id == location.id else { return }
            airTask = nil
            if let report { airCache[location.id] = (report, .now) }
        }
    }

    func loadDemo() {
        stop()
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
                                                   weatherCode: second ? 3 : 2, isDay: second ? 0 : 1, windSpeed: second ? 19 : 14,
                                                   rain: 0, humidity: second ? 82 : 64, uvIndex: second ? 0 : 4),
                                    hourly: .init(time: (1...8).map { time - 600 + Double($0) * 3600 },
                                                  temperature: temperatures, weatherCode: codes,
                                                  isDay: second ? [0, 0, 0, 0, 0, 0, 0, 0] : [1, 1, 1, 1, 1, 1, 1, 1],
                                                  precipitationProbability: second ? [25, 62, 75, 80, 30, 25, 15, 8] : [20, 10, 5, 5, 10, 15, 15, 20],
                                                  apparentTemperature: second ? [10, 9, 8, 8, 7, 7, 6, 6] : [17, 18, 18, 18, 17, 16, 14, 13]),
                                    daily: .init(low: [second ? 8 : 13, 14, 16, 14, 17, 15, 15],
                                                 high: [second ? 14 : 19, 23, 24, 20, 18, 21, 22],
                                                 time: (0..<7).map { time - 36000 + Double($0) * 86400 },
                                                 code: [2, 1, 0, 3, 61, 2, 1], sunrise: [time - (second ? 55500 : 19000)], sunset: [time + (second ? 7300 : 37500)]),
                                    rain: second ? .init(time: [time + 900, time + 1800, time + 2700], rain: [0, 0, 0.3]) : nil)
            cache[location.id] = Cached(forecast: forecast, fetchedAt: Self.demoTime)
            airCache[location.id] = (AirQuality(us: second ? 28 : 43, european: second ? 15 : 27), Self.demoTime)
        }
    }

    private static let demoTime = Date(timeIntervalSince1970: 1_749_837_000)
    private static let demoPlaces = [
        Place.sanFrancisco,
        Place(name: "Copenhagen", region: "Denmark", latitude: 55.6761, longitude: 12.5683),
    ]
}
