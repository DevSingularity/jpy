import Foundation

enum OpenMeteo {
    struct ClosedForecastResponse: Decodable {
        var timezone: String
        var utcOffsetSeconds: Int
        var current: Forecast.Current
        var hourly: Hours
        var rain: Forecast.Rain?

        struct Hours: Decodable {
            var time: [TimeInterval]
            var precipitationProbability: [Int?]
            var weatherCode: [Int?]

            enum CodingKeys: String, CodingKey {
                case time
                case precipitationProbability = "precipitation_probability"
                case weatherCode = "weather_code"
            }
        }

        var forecast: Forecast {
            Forecast(timezone: timezone, utcOffsetSeconds: utcOffsetSeconds, current: current,
                     hourly: .init(time: hourly.time, temperature: [], weatherCode: hourly.weatherCode, isDay: [], precipitationProbability: hourly.precipitationProbability),
                     daily: .init(low: [], high: []), rain: rain)
        }

        enum CodingKeys: String, CodingKey {
            case timezone, current, hourly
            case utcOffsetSeconds = "utc_offset_seconds"
            case rain = "minutely_15"
        }
    }

    private struct AirQualityResponse: Decodable {
        var current: AirQuality
    }

    private struct SearchResults: Decodable {
        struct City: Decodable {
            var name: String
            var latitude: Double
            var longitude: Double
            var admin1: String?
            var country: String?

            var place: Place {
                let region = admin1 == country ? country ?? "" : [admin1, country].compactMap { $0 }.joined(separator: ", ")
                return Place(name: name, region: region, latitude: latitude, longitude: longitude)
            }
        }

        var results: [City]?
    }

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        // Left alone, these two would name the app, the system and the person's languages.
        config.httpAdditionalHeaders = ["User-Agent": "WeatherClient/1.0", "Accept-Language": "en"]
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    static func forecast(for place: Place) async throws -> Forecast {
        try await request("api.open-meteo.com", "/v1/forecast", [
            "latitude": String(place.latitude), "longitude": String(place.longitude),
            "current": "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,rain,relative_humidity_2m,uv_index",
            "hourly": "temperature_2m,apparent_temperature,weather_code,is_day,precipitation_probability",
            "daily": "temperature_2m_min,temperature_2m_max,weather_code,sunrise,sunset",
            "minutely_15": "rain", "forecast_minutely_15": "10",
            "temperature_unit": "celsius", "wind_speed_unit": "kmh",
            "forecast_days": "7", "forecast_hours": "13", "timezone": "auto", "timeformat": "unixtime",
        ])
    }

    static func airQuality(for place: Place) async throws -> AirQuality {
        let response: AirQualityResponse = try await request("air-quality-api.open-meteo.com", "/v1/air-quality", [
            "latitude": String(place.latitude), "longitude": String(place.longitude),
            "current": "us_aqi,european_aqi",
        ])
        return response.current
    }

    static func closedForecast(for place: Place) async throws -> Forecast {
        let response: ClosedForecastResponse = try await request("api.open-meteo.com", "/v1/forecast", [
            "latitude": String(place.latitude), "longitude": String(place.longitude),
            "timezone": "auto", "timeformat": "unixtime",
        ].merging(closedFields) { $1 })
        return response.forecast
    }

    /// Enough for the closed notch. The quarter hours tell of rain that starts before the next hour.
    static let closedFields = [
        "current": "temperature_2m,weather_code,is_day,rain",
        "hourly": "precipitation_probability,weather_code", "forecast_hours": "13",
        "minutely_15": "rain", "forecast_minutely_15": "10",
    ]

    static func search(_ query: String) async throws -> [Place] {
        let response: SearchResults = try await request("geocoding-api.open-meteo.com", "/v1/search", [
            "name": query, "count": "6",
        ])
        var seen: Set<String> = []
        return (response.results ?? []).map(\.place).filter { seen.insert($0.id).inserted }
    }

    private static func request<Value: Decodable>(_ host: String, _ path: String, _ query: [String: String]) async throws -> Value {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await session.answer(to: URLRequest(url: url))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Value.self, from: data)
    }
}
