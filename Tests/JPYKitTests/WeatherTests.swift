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

    @Test func decodesForecastFields() throws {
        let forecast = try JSONDecoder().decode(Forecast.self, from: Data(response.utf8))
        #expect(forecast.current.temperature == 11.4)
        #expect(forecast.current.apparentTemperature == 9.1)
        #expect(forecast.current.windSpeed == 18.2)
        #expect(forecast.current.condition.symbol == "cloud.moon.fill")
        #expect(forecast.daily.low == [7, 5])
        #expect(forecast.daily.high == [16, 14])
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
        model.removePlace(original)
        #expect(model.place == paris)
        model.removePlace(paris)
        #expect(model.place == tokyo)
        model.removePlace(tokyo)
        #expect(model.places == [tokyo])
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
