import Foundation
import Testing
@testable import JPYKit

struct WeatherTests {
    private let response = """
    {
      "timezone": "America/Los_Angeles",
      "utc_offset_seconds": -28800,
      "current": {"time":1704072600,"temperature_2m":11.4,"apparent_temperature":9.1,"weather_code":2,"is_day":0,"wind_speed_10m":18.2},
      "hourly": {
        "time":[1704067200,1704070800,1704074400,1704078000,1704081600,1704085200],
        "temperature_2m":[12,11.4,11,null,10,9],"weather_code":[3,2,2,null,61,0],"is_day":[0,0,0,0,0,0]
      },
      "daily": {"time":[1704009600,1704096000],"temperature_2m_min":[7,5],"temperature_2m_max":[16,14]}
    }
    """

    @MainActor @Test func knowsThatNobodyChoseTheCity() {
        let preferences = Preferences(defaults: nil), model = WeatherModel(preferences: preferences)
        #expect(model.isGuess)
        preferences.values.places = [Place(name: "Oslo", region: "Norway", latitude: 59.9, longitude: 10.7)]
        #expect(!model.isGuess)
    }

    @MainActor @Test func escapeClosesAnOpenListFirst() {
        let model = WeatherModel(preferences: Preferences(defaults: nil))
        #expect(!model.escape())
        for list in [WeatherList.places, .details] {
            model.list = list
            #expect(model.escape() && model.list == nil && !model.escape())
        }
        model.list = .details
        model.stop()
        #expect(!model.escape(), "Nothing on a hidden tile takes the key.")
    }

    @Test func decodesForecastFields() throws {
        let forecast = try JSONDecoder().decode(Forecast.self, from: Data(response.utf8))
        #expect(forecast.current.temperature == 11.4)
        #expect(forecast.current.apparentTemperature == 9.1)
        #expect(forecast.current.windSpeed == 18.2)
        #expect(forecast.current.condition.symbol == "cloud.moon.fill")
        #expect(forecast.daily.low == [7, 5])
        #expect(forecast.daily.high == [16, 14])
    }

    /// What the closed notch asks for, as Open-Meteo answered it, with rain in 20 minutes.
    @Test func theClosedNotchKnowsAboutRainInTwentyMinutes() throws {
        let answer = """
        {"timezone":"Europe/London","utc_offset_seconds":0,
         "current":{"time":1798663500,"interval":900,"temperature_2m":7.1,"weather_code":2,"is_day":0,"rain":0.00},
         "minutely_15":{"time":[1798663500,1798664400,1798665300,1798666200],"rain":[0.00,0.00,0.40,0.90]},
         "hourly":{"time":[1798660800,1798664400,1798668000,1798671600],"precipitation_probability":[4,10,20,0],"weather_code":[0,3,3,3]}}
        """
        let forecast = try JSONDecoder().decode(OpenMeteo.ClosedForecastResponse.self, from: Data(answer.utf8)).forecast
        let now = Date(timeIntervalSince1970: 1798665300 - 20 * 60)
        #expect(forecast.rainChange(at: now) == RainChange(starts: true, minutes: 20) && forecast.umbrella(at: now) == .init())
        #expect(OpenMeteo.closedFields["minutely_15"] == "rain", "An answer has only what was asked for")
    }

    @Test func selectsUpcomingHoursAndUsesPlaceTimeZone() throws {
        let forecast = try JSONDecoder().decode(Forecast.self, from: Data(response.utf8))
        let cutoff = Date(timeIntervalSince1970: forecast.current.time)
        let hours = forecast.nextHours(after: cutoff, count: 2)
        #expect(hours.map(\.temperature) == [11, 10])
        #expect(hours.map(\.condition.title) == ["Partly cloudy", "Rain"])
        let first = try #require(hours.first)
        #expect(forecast.timeZone.identifier == "America/Los_Angeles")
        #expect(forecast.hourLabel(for: first.time, locale: Locale(identifier: "en_US")).hasPrefix("6"))
        #expect(forecast.nextHours(after: cutoff.addingTimeInterval(12 * 3600), count: 2).isEmpty)
    }

    @Test func mapsWMOWeatherAndNightSymbols() {
        #expect(WeatherCondition(code: 0, isDay: true).symbol == "sun.max.fill")
        #expect(WeatherCondition(code: 0, isDay: false).symbol == "moon.stars.fill")
        #expect(WeatherCondition(code: 80, isDay: false).symbol == "cloud.moon.rain.fill")
        #expect(WeatherCondition(code: 66, isDay: true).title == "Freezing rain")
        #expect(WeatherCondition(code: 73, isDay: true).symbol == "cloud.snow.fill")
        #expect(WeatherCondition(code: 99, isDay: false).title == "Thunderstorms with hail")
        #expect(WeatherCondition(code: nil, isDay: true).title == "Unknown weather")
    }

    @Test func formatsThePreferredTemperatureUnit() {
        let locale = Locale(identifier: "en_US")
        #expect(TemperatureUnit.celsius.format(17.4, includeUnit: true, locale: locale) == "17°C")
        #expect(TemperatureUnit.fahrenheit.format(17.4, includeUnit: true, locale: locale) == "63°F")
        #expect(TemperatureUnit.celsius.format(-4.7, locale: locale) == "-5°")
        #expect(TemperatureUnit.celsius.format(-0.1, locale: locale) == "0°")
        #expect(TemperatureUnit.fahrenheit.format(-40, locale: locale) == "-40°")
    }

    @Test @MainActor func maintainsTheSelectedPlaceAndKeepsOneSaved() {
        let preferences = Preferences(defaults: nil)
        let model = WeatherModel(preferences: preferences)
        let original = model.place
        let paris = Place(name: "Paris", region: "France", latitude: 48.85, longitude: 2.35)
        let tokyo = Place(name: "Tokyo", region: "Japan", latitude: 35.68, longitude: 139.69)
        model.addPlace(paris)
        model.addPlace(tokyo)
        model.selectPlace(paris)
        model.setName("  Paris office  ", for: paris)
        model.movePlace(paris, by: -1)
        #expect(model.places.first == paris)
        #expect(model.place == paris)
        #expect(model.displayName(for: paris) == "Paris office")
        model.removePlace(original)
        #expect(model.place == paris)
        model.removePlace(paris)
        #expect(model.place == tokyo)
        #expect(model.options.placeNames[paris.id] == nil)
        model.removePlace(tokyo)
        #expect(model.places == [tokyo])
    }

    @Test func oldWeatherOptionsKeepTheirPlaceAndUnitWhenNewDefaultsAreAdded() throws {
        let saved = try #require("""
        {"temperatureUnit":"fahrenheit","weatherOptions":{"placeNames":{"1.0,2.0":"Home"}}}
        """.data(using: .utf8))
        var values = Preferences.decode(saved)
        #expect(values.temperatureUnit == .fahrenheit)
        #expect(values.weatherOptions.placeNames["1.0,2.0"] == "Home")
        #expect(values.weatherOptions.period == .hourly)
        #expect(values.weatherOptions.details == [.rain, .wind])
        values.weatherOptions.details = [.airQuality, .sunset]
        values.weatherOptions.closed = .temperatureAndRain
        let encoded = try #require(Preferences.encode(values))
        #expect(Preferences.decode(encoded).weatherOptions == values.weatherOptions)
    }

    @Test func rainSentenceRequiresAChangeInTheNextTwoHours() throws {
        var report = try JSONDecoder().decode(Forecast.self, from: Data(response.utf8))
        let now = report.current.time
        let date = Date(timeIntervalSince1970: now)
        report.current.rain = 0
        report.rain = Forecast.Rain(time: [now + 900, now + 1800, now + 9000], rain: [0, 0.2, 0.3])
        #expect(report.rainChange(at: date)?.sentence == "Rain starts in 30 min.")
        #expect(RainChange(starts: true, minutes: 116).sentence == "Rain starts in 1 h 56 min.")
        #expect(RainChange(starts: false, minutes: 120).sentence == "Rain stops in 2 h.")
        report.current.rain = 0.4
        #expect(report.rainChange(at: date)?.sentence == "Rain stops in 15 min.")
        report.current.rain = 0
        report.rain?.rain = [0, 0, 0.3]
        #expect(report.rainChange(at: date) == nil)
    }

    @Test func detailsUseTheRequestedUnitsAndLocalDay() throws {
        var report = try JSONDecoder().decode(Forecast.self, from: Data(response.utf8))
        report.current.rain = 2.54
        report.current.uvIndex = 4
        report.hourly.precipitationProbability = [2, 4, 60, 33, 40, 2]
        report.daily.time = [1704009600, 1704096000]
        report.daily.code = [2, 0]
        let date = Date(timeIntervalSince1970: report.current.time)
        var options = WeatherOptions()
        options.details = [.rain, .uv, .airQuality]
        options.airQualityScale = .european
        let details = report.readings(options: options, airQuality: AirQuality(us: 35, european: 21), at: date)
        #expect(details.map(\.detail) == [.rain, .uv, .airQuality])
        #expect(details.first?.value.hasPrefix("60%") == true)
        #expect(details.last?.value == "21 EU AQI")
        #expect(report.days(from: date, count: 2).map(\.high) == [16, 14])
        let locale = Locale(identifier: "en_US")
        #expect(WeatherRainUnit.inches.format(2.54, locale: locale) == "0.1 in")
        #expect(WeatherWindUnit.milesPerHour.format(16.09344, locale: locale) == "10 mph")
    }

    @Test @MainActor func closedNotchUsesBothWingsOnlyWhenEnabled() {
        let preferences = Preferences(defaults: nil)
        let model = WeatherModel(preferences: preferences)
        model.loadDemo()
        #expect(model.compact == nil)

        preferences.values.compactOrder = [.weather]
        preferences.values.temperatureUnit = .celsius
        #expect(model.compact?.leading == nil)
        #expect(model.compact?.text == "17°")
        preferences.values.weatherOptions.closed = .temperatureAndRain
        #expect(model.compact?.leading == "17°")
        #expect(model.compact?.text == "20%")
        preferences.values.temperatureUnit = .fahrenheit
        #expect(model.compact?.leading == "63°")
    }

    @Test @MainActor func stopsClosedSamplingAndDiscardsThePreviousPlaceRequest() async throws {
        let preferences = Preferences(defaults: nil)
        let report = try JSONDecoder().decode(Forecast.self, from: Data(response.utf8))
        let full = WeatherFetchProbe()
        let closed = WeatherFetchProbe()
        defer { closed.finish(with: report) }
        let model = WeatherModel(preferences: preferences, fetchForecast: full.fetch, fetchClosedForecast: closed.fetch)
        let other = Place(name: "Paris", region: "France", latitude: 48.85, longitude: 2.35)
        model.start()
        #expect(!model.isRefreshing)
        preferences.values.compactOrder = [.weather]
        try await eventually("Closed weather starts when enabled") { closed.requests.count == 1 }
        model.addPlace(other)
        try await eventually("Changing place starts a new request") { closed.requests.count == 2 }
        preferences.values.compactOrder = []
        try await eventually("Disabling closed weather stops its request") { !model.isRefreshing }
        closed.finish(with: report)
        try await eventually("Cancelled requests finish") { closed.finished == 2 }
        #expect(full.requests.isEmpty)
        #expect(closed.cancelled == 2)
        #expect(model.forecast == nil)
        #expect(model.compact == nil)
        model.stop()
    }
}

@MainActor
private final class WeatherFetchProbe {
    var requests: [String] = []
    var finished = 0
    var cancelled = 0
    private var replies: [CheckedContinuation<Forecast, any Error>] = []

    func fetch(_ place: Place) async throws -> Forecast {
        requests.append(place.id)
        defer {
            finished += 1
            if Task.isCancelled { cancelled += 1 }
        }
        return try await withCheckedThrowingContinuation { replies.append($0) }
    }

    func finish(with report: Forecast) {
        let pending = replies
        replies = []
        for reply in pending { reply.resume(returning: report) }
    }
}

@Suite struct LocalPlaceTests {
    private let table = """
    # A comment
    IN\t+2232+08822\tAsia/Kolkata
    US\t+340308-1181434\tAmerica/Los_Angeles\tPacific
    """

    private func zone(_ name: String) -> TimeZone { TimeZone(identifier: name) ?? .gmt }

    @Test func theTimeZoneNamesTheFirstCity() throws {
        let kolkata = try #require(Place.named(after: zone("Asia/Calcutta"), in: table))
        #expect(kolkata.name == "Kolkata" && kolkata.region == "India")
        #expect(abs(kolkata.latitude - 22.533) < 0.001 && abs(kolkata.longitude - 88.367) < 0.001)
        let west = try #require(Place.named(after: zone("America/Los_Angeles"), in: table))
        #expect(west.name == "Los Angeles" && abs(west.latitude - 34.052) < 0.001 && abs(west.longitude + 118.243) < 0.001)
        #expect(Place.named(after: .gmt, in: table) == nil)
    }

    @Test func retiredNamesLeadToTodaysCity() throws {
        #expect(Place.renamed(zone("America/Montreal"), in: "# x\nL America/Toronto America/Montreal")?.identifier == "America/Toronto")
        let lost = TimeZone.knownTimeZoneIdentifiers.filter { id in
            id.contains("/") && Place.named(after: zone(id), in: Place.zoneTable) == nil
                && Place.renamed(zone(id)).flatMap { Place.named(after: $0, in: Place.zoneTable) } == nil
        }
        #expect(lost == [])
    }

    @Test func theTableOnThisMacCanBeRead() throws {
        let place = try #require(Place.named(after: zone("Europe/Copenhagen"), in: Place.zoneTable))
        #expect(place.region == "Denmark" && abs(place.latitude - 55.67) < 0.05)
    }

    @MainActor @Test func theirOwnCityIsNotSuggestedAsAnother() {
        func zones(_ home: String) -> [String] {
            ClocksModel(preferences: Preferences(defaults: nil), now: Date.init, localTimeZone: TimeZone(identifier: home)).places.map(\.zone)
        }
        #expect(zones("Europe/London") == ["America/New_York", "Asia/Tokyo"] && zones("Asia/Kolkata").count == 3)
    }
}
