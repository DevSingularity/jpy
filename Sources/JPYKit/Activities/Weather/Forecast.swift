import Foundation

struct Forecast: Decodable, Sendable {
    struct Current: Decodable, Sendable {
        var time: TimeInterval
        var temperature: Double
        var apparentTemperature: Double?
        var weatherCode: Int?
        var isDay: Int?
        var windSpeed: Double?
        var rain: Double? = nil
        var humidity: Int? = nil
        var uvIndex: Double? = nil

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case apparentTemperature = "apparent_temperature"
            case weatherCode = "weather_code"
            case isDay = "is_day"
            case windSpeed = "wind_speed_10m"
            case rain
            case humidity = "relative_humidity_2m"
            case uvIndex = "uv_index"
        }

        var condition: WeatherCondition { WeatherCondition(code: weatherCode, isDay: isDay != 0) }
    }

    struct Hourly: Decodable, Sendable {
        var time: [TimeInterval]
        var temperature: [Double?]
        var weatherCode: [Int?]
        var isDay: [Int?]
        var precipitationProbability: [Int?]? = nil
        var apparentTemperature: [Double?]? = nil

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case weatherCode = "weather_code"
            case isDay = "is_day"
            case precipitationProbability = "precipitation_probability"
            case apparentTemperature = "apparent_temperature"
        }
    }

    struct Daily: Decodable, Sendable {
        var low: [Double?]
        var high: [Double?]
        var time: [TimeInterval]? = nil
        var code: [Int?]? = nil
        var sunrise: [TimeInterval?]? = nil
        var sunset: [TimeInterval?]? = nil

        enum CodingKeys: String, CodingKey {
            case low = "temperature_2m_min"
            case high = "temperature_2m_max"
            case time, sunrise, sunset
            case code = "weather_code"
        }
    }

    struct Hour: Identifiable {
        var time: Date
        var temperature: Double
        var condition: WeatherCondition
        var id: Date { time }
    }

    struct Day: Identifiable {
        var time: Date
        var high: Double
        var low: Double
        var condition: WeatherCondition
        var id: Date { time }
    }

    struct Rain: Decodable, Sendable {
        var time: [TimeInterval]
        var rain: [Double?]
    }

    var timezone: String
    var utcOffsetSeconds: Int
    var current: Current
    var hourly: Hourly
    var daily: Daily
    var rain: Rain? = nil

    enum CodingKeys: String, CodingKey {
        case timezone, current, hourly, daily
        case utcOffsetSeconds = "utc_offset_seconds"
        case rain = "minutely_15"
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

    func dayIndex(at date: Date) -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return daily.time?.firstIndex {
            calendar.isDate(Date(timeIntervalSince1970: $0), inSameDayAs: date)
        }
    }

    func days(from date: Date, count: Int) -> [Day] {
        guard let dates = daily.time, let codes = daily.code,
              let start = dayIndex(at: date) else { return [] }
        let values = zip(zip(dates, codes), zip(daily.high, daily.low))
        return Array(values.dropFirst(start).lazy.compactMap { identifiers, limits -> Day? in
            guard let high = limits.0, let low = limits.1 else { return nil }
            return Day(time: Date(timeIntervalSince1970: identifiers.0), high: high, low: low,
                       condition: WeatherCondition(code: identifiers.1, isDay: true))
        }.prefix(count))
    }

    func rainChance(at date: Date) -> Int? {
        guard let chances = hourly.precipitationProbability,
              let next = zip(hourly.time, chances).first(where: { $0.0 > date.timeIntervalSince1970 }),
              next.0 - date.timeIntervalSince1970 <= 3600 else { return nil }
        return next.1
    }

    func rainChange(at date: Date) -> RainChange? {
        guard let rain, let currentRain = current.rain else { return nil }
        let now = date.timeIntervalSince1970
        guard abs(now - current.time) < 3600 else { return nil }
        let isRaining = currentRain >= 0.1
        for (time, amount) in zip(rain.time, rain.rain) where time > now && time <= now + 7200 {
            guard let amount else { return nil }
            if (amount >= 0.1) != isRaining {
                return RainChange(starts: !isRaining, minutes: Int(ceil((time - now) / 60)))
            }
        }
        return nil
    }
}

struct RainChange: Equatable {
    let starts: Bool
    let minutes: Int

    var sentence: String {
        let hours = minutes / 60, rest = minutes % 60
        let wait = [hours > 0 ? "\(hours) h" : nil, rest > 0 ? "\(rest) min" : nil].compactMap { $0 }.joined(separator: " ")
        return "Rain \(starts ? "starts" : "stops") in \(wait)."
    }
}

struct AirQuality: Decodable, Sendable {
    var us: Int?
    var european: Int?

    enum CodingKeys: String, CodingKey {
        case us = "us_aqi"
        case european = "european_aqi"
    }

    func index(for scale: WeatherAirQualityScale) -> Int? {
        scale == .us ? us : european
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
        default: (title, symbol) = ("Unknown weather", "questionmark.circle")
        }
    }
}

extension TemperatureUnit {
    func rounded(_ celsius: Double) -> Double { (self == .celsius ? celsius : celsius * 9 / 5 + 32).rounded() }

    func format(_ celsius: Double, includeUnit: Bool = false, locale: Locale = .current) -> String {
        let value = rounded(celsius)
        let number = (value == 0 ? 0 : value).formatted(.number.precision(.fractionLength(0)).locale(locale))
        return number + "°" + (includeUnit ? (self == .celsius ? "C" : "F") : "")
    }
}
