import SwiftUI

/// What to take along, for the hours somebody is likely to be out.
struct WeatherAdvice: Equatable {
    /// When it starts to be needed. nil from `from` means already now.
    struct Need: Equatable { var from: Date? }

    static let reach: TimeInterval = 12 * 3600
    /// The chance from which people are glad they took one.
    static let rainChance = 40
    static let jacketChoices = [5, 10, 13, 15, 18, 20]

    var umbrella: Need?
    var jacket: Need?
    /// The coldest it feels in that time.
    var coldest: Double
}

extension Forecast {
    /// nil when the forecast does not say how cold it feels. Compares what is shown, so 14.6 is not colder than 15.
    func advice(at date: Date, jacketBelow limit: Int, unit: TemperatureUnit = .celsius) -> WeatherAdvice? {
        guard let feels = hourly.apparentTemperature, let feelsNow = current.apparentTemperature else { return nil }
        let start = date.timeIntervalSince1970
        let hours = hourly.time.indices.filter { hourly.time[$0] > start && hourly.time[$0] <= start + WeatherAdvice.reach && !isNight(hourly.time[$0], after: start) }
        guard !hours.isEmpty else { return nil }
        let cold = hours.compactMap { index in feels.indices.contains(index) ? feels[index].map { (hourly.time[index], $0) } : nil }
        func isCold(_ celsius: Double) -> Bool { unit.rounded(celsius) < unit.rounded(Double(limit)) }
        let jacket: WeatherAdvice.Need? = isCold(feelsNow) ? .init() : cold.first { isCold($0.1) }.map { .init(from: Date(timeIntervalSince1970: $0.0)) }
        return WeatherAdvice(umbrella: umbrella(in: hours, at: start), jacket: jacket, coldest: min(feelsNow, cold.map(\.1).min() ?? feelsNow))
    }

    func umbrella(at date: Date) -> WeatherAdvice.Need? {
        let start = date.timeIntervalSince1970
        return umbrella(in: hourly.time.indices.filter { hourly.time[$0] > start && hourly.time[$0] <= start + WeatherAdvice.reach && !isNight(hourly.time[$0], after: start) }, at: start)
    }

    /// A chance covers the hour before its time. An umbrella is no help in snow.
    private func umbrella(in hours: [Int], at start: TimeInterval) -> WeatherAdvice.Need? {
        // Showers are not in the reading for rain.
        if current.rain ?? 0 >= 0.1 || WeatherCondition.isWet(current.weatherCode) { return .init() }
        // The quarter hours know better than the chance for the hour.
        if rainChange(at: Date(timeIntervalSince1970: start))?.starts == true { return .init() }
        let chances = hourly.precipitationProbability ?? [], codes = hourly.weatherCode
        let first = hours.first { index in
            let code = codes.indices.contains(index) ? codes[index] : nil
            guard let chance = chances.indices.contains(index) ? chances[index] : nil else { return false }
            return chance >= WeatherAdvice.rainChance && !WeatherCondition.isSnow(code)
        }
        return first.map { hourly.time[$0] - 3600 <= start ? .init() : .init(from: Date(timeIntervalSince1970: hourly.time[$0] - 3600)) }
    }

    /// From midnight to six nobody asks, except about the next hour.
    private func isNight(_ time: TimeInterval, after start: TimeInterval) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return time - start > 3600 && calendar.component(.hour, from: Date(timeIntervalSince1970: time)) < 6
    }

    /// "2 PM" as under the hours, but "14:00", because "from 14" says too little.
    func clockLabel(for date: Date, locale: Locale = .current) -> String {
        let label = hourLabel(for: date, locale: locale)
        return label.allSatisfy(\.isNumber) ? label + ":00" : label
    }
}

extension WeatherCondition {
    static func isSnow(_ code: Int?) -> Bool { code.map { [71, 73, 75, 77, 85, 86].contains($0) } ?? false }
    static func isWet(_ code: Int?) -> Bool { code.map { [51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82, 95, 96, 99].contains($0) } ?? false }
}

extension WeatherAdvice {
    /// In the order they are needed. A short one names only the first time.
    func sentence(isShort: Bool, locale: Locale = .current, in report: Forecast) -> String {
        let needs = [("umbrella", umbrella), ("jacket", jacket)].compactMap { name, need in need.map { (name, $0.from) } }
            .sorted { ($0.1 ?? .distantPast) < ($1.1 ?? .distantPast) }
        guard !needs.isEmpty else { return "No jacket or umbrella" }
        let words = needs.enumerated().map { index, need in
            guard let from = need.1, !isShort || index == 0 || needs[0].1 == nil else { return need.0 }
            return "\(need.0) from \(report.clockLabel(for: from, locale: locale))"
        }
        let text = words.joined(separator: needs.allSatisfy { $0.1 == nil } ? " and " : ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    var symbol: String { umbrella != nil ? "umbrella.fill" : jacket != nil ? "jacket.fill" : "checkmark" }
}

struct WeatherAdviceLine: View {
    let advice: WeatherAdvice
    let report: Forecast
    let unit: TemperatureUnit

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(isShort: false, saysHowCold: true)
            line(isShort: false, saysHowCold: false)
            line(isShort: true, saysHowCold: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(advice.sentence(isShort: false, in: report) + (advice.jacket == nil ? "" : ", \(cold)"))
    }

    private var cold: String { "Feels as low as \(unit.format(advice.coldest))" }

    private func line(isShort: Bool, saysHowCold: Bool) -> some View {
        HStack(spacing: 8) {
            Label(advice.sentence(isShort: isShort, in: report), systemImage: advice.symbol).font(.islandTitle)
            if saysHowCold, advice.jacket != nil { Text(cold).font(.islandCaption).foregroundStyle(Theme.secondary) }
        }
        .lineLimit(1)
        .fixedSize()
    }
}
