import Foundation

struct Forecast: Decodable, Sendable {
    struct Current: Decodable, Sendable {
        var time: TimeInterval
        var temperature: Double
        var apparentTemperature: Double?
        var weatherCode: Int?
        var isDay: Int?
        var windSpeed: Double?

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case apparentTemperature = "apparent_temperature"
            case weatherCode = "weather_code"
            case isDay = "is_day"
            case windSpeed = "wind_speed_10m"
        }

        var condition: WeatherCondition { WeatherCondition(code: weatherCode, isDay: isDay != 0) }
    }

    struct Hourly: Decodable, Sendable {
        var time: [TimeInterval]
        var temperature: [Double?]
        var weatherCode: [Int?]
        var isDay: [Int?]

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case weatherCode = "weather_code"
            case isDay = "is_day"
        }
    }

    struct Daily: Decodable, Sendable {
        var low: [Double?]
        var high: [Double?]

        enum CodingKeys: String, CodingKey {
            case low = "temperature_2m_min"
            case high = "temperature_2m_max"
        }
    }

    struct Hour: Identifiable {
        var time: Date
        var temperature: Double
        var condition: WeatherCondition
        var id: Date { time }
    }

    var timezone: String
    var utcOffsetSeconds: Int
    var current: Current
    var hourly: Hourly
    var daily: Daily

    enum CodingKeys: String, CodingKey {
        case timezone, current, hourly, daily
        case utcOffsetSeconds = "utc_offset_seconds"
    }

    var timeZone: TimeZone {
        TimeZone(identifier: timezone) ?? TimeZone(secondsFromGMT: utcOffsetSeconds) ?? .gmt
    }

    func nextHours(after date: Date, count: Int) -> [Hour] {
        let rows = zip(zip(hourly.time, hourly.temperature), zip(hourly.weatherCode, hourly.isDay))
        return Array(rows.lazy.compactMap { readings, conditions -> Hour? in
            let (timestamp, temperature) = readings
            let (code, isDay) = conditions
            guard timestamp > date.timeIntervalSince1970, let temperature else { return nil }
            return Hour(time: Date(timeIntervalSince1970: timestamp), temperature: temperature,
                        condition: WeatherCondition(code: code, isDay: isDay != 0))
        }.prefix(count))
    }

    func hourLabel(for date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).hour(.defaultDigits(amPM: .abbreviated)))
    }
}

struct WeatherCondition: Equatable {
    let title: String
    let symbol: String

    init(code: Int?, isDay: Bool) {
        switch code {
        case 0: (title, symbol) = ("Clear", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 1: (title, symbol) = ("Mostly clear", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 2: (title, symbol) = ("Partly cloudy", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: (title, symbol) = ("Overcast", "cloud.fill")
        case 45: (title, symbol) = ("Fog", "cloud.fog.fill")
        case 48: (title, symbol) = ("Rime fog", "cloud.fog.fill")
        case 51, 53, 55: (title, symbol) = ("Drizzle", "cloud.drizzle.fill")
        case 56, 57: (title, symbol) = ("Freezing drizzle", "cloud.sleet.fill")
        case 61, 63: (title, symbol) = ("Rain", "cloud.rain.fill")
        case 65: (title, symbol) = ("Heavy rain", "cloud.heavyrain.fill")
        case 66, 67: (title, symbol) = ("Freezing rain", "cloud.sleet.fill")
        case 71, 73: (title, symbol) = ("Snow", "cloud.snow.fill")
        case 75: (title, symbol) = ("Heavy snow", "cloud.snow.fill")
        case 77: (title, symbol) = ("Snow grains", "cloud.snow.fill")
        case 80, 81: (title, symbol) = ("Showers", isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill")
        case 82: (title, symbol) = ("Heavy showers", "cloud.heavyrain.fill")
        case 85, 86: (title, symbol) = ("Snow showers", "cloud.snow.fill")
        case 95: (title, symbol) = ("Thunderstorms", "cloud.bolt.rain.fill")
        case 96, 99: (title, symbol) = ("Thunderstorms with hail", "cloud.hail.fill")
        default: (title, symbol) = ("Conditions unavailable", "questionmark.circle")
        }
    }
}

extension TemperatureUnit {
    func format(_ celsius: Double, includeUnit: Bool = false, locale: Locale = .current) -> String {
        let value = (self == .celsius ? celsius : celsius * 9 / 5 + 32).rounded()
        let number = (value == 0 ? 0 : value).formatted(.number.precision(.fractionLength(0)).locale(locale))
        return number + "°" + (includeUnit ? (self == .celsius ? "C" : "F") : "")
    }
}
