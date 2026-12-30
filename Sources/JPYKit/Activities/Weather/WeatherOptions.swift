import Foundation

struct WeatherOptions: Codable, Equatable {
    var placeNames: [String: String] = [:]
    var details: [WeatherDetail] = [.rain, .wind]
    var windUnit: WeatherWindUnit = Locale.current.measurementSystem == .us ? .milesPerHour : .kilometersPerHour
    var rainUnit: WeatherRainUnit = Locale.current.measurementSystem == .us ? .inches : .millimeters
    var airQualityScale: WeatherAirQualityScale = .us
    var period: WeatherPeriod = .hourly
    var closed: WeatherClosedDisplay = .temperature
    /// Degrees Celsius it has to feel like. People differ a lot here.
    var jacketBelow = 15
}

enum WeatherPeriod: String, CaseIterable, Codable {
    case hourly, daily
    var title: String { self == .hourly ? "Hourly" : "Daily" }
}

enum WeatherClosedDisplay: String, CaseIterable, Codable {
    case temperature, temperatureAndRain
    var title: String { self == .temperature ? "Temperature" : "Temperature and rain chance" }
}

enum WeatherDetail: String, CaseIterable, Codable {
    case rain, wind, uv, humidity, airQuality, sunrise, sunset

    var title: String {
        switch self {
        case .rain: "Rain"
        case .wind: "Wind"
        case .uv: "UV index"
        case .humidity: "Humidity"
        case .airQuality: "Air quality"
        case .sunrise: "Sunrise"
        case .sunset: "Sunset"
        }
    }

    var symbol: String {
        switch self {
        case .rain: "drop"
        case .wind: "wind"
        case .uv: "sun.max"
        case .humidity: "humidity"
        case .airQuality: "aqi.medium"
        case .sunrise: "sunrise"
        case .sunset: "sunset"
        }
    }
}

enum WeatherWindUnit: String, CaseIterable, Codable {
    case kilometersPerHour, milesPerHour, metersPerSecond

    var title: String {
        switch self {
        case .kilometersPerHour: "km/h"
        case .milesPerHour: "mph"
        case .metersPerSecond: "m/s"
        }
    }

    func format(_ kilometersPerHour: Double, locale: Locale = .current) -> String {
        let value = switch self {
        case .kilometersPerHour: kilometersPerHour
        case .milesPerHour: kilometersPerHour / 1.609344
        case .metersPerSecond: kilometersPerHour / 3.6
        }
        return value.formatted(.number.precision(.fractionLength(0)).locale(locale)) + " " + title
    }
}

enum WeatherRainUnit: String, CaseIterable, Codable {
    case millimeters, inches
    var title: String { self == .millimeters ? "mm" : "in" }

    func format(_ millimeters: Double, locale: Locale = .current) -> String {
        let value = self == .millimeters ? millimeters : millimeters / 25.4
        let digits = self == .millimeters ? 1 : 2
        return value.formatted(.number.precision(.fractionLength(0...digits)).locale(locale)) + " " + title
    }
}

enum WeatherAirQualityScale: String, CaseIterable, Codable {
    case us, european
    var title: String { self == .us ? "US AQI" : "European AQI" }
}
