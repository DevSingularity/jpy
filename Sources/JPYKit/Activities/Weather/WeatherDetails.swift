import SwiftUI

struct WeatherReading: Identifiable {
    let detail: WeatherDetail
    let value: String
    var id: WeatherDetail { detail }
}

extension Forecast {
    func readings(options: WeatherOptions, airQuality: AirQuality?, at date: Date) -> [WeatherReading] {
        let details = WeatherDetail.allCases.filter(options.details.contains)
        return details.map { (detail: WeatherDetail) -> WeatherReading in
            let value: String?
            switch detail {
            case .rain:
                let chance = rainChance(at: date).map { "\($0)%" }
                let amount = current.rain.flatMap { $0 > 0 ? options.rainUnit.format($0) : nil }
                let pieces = [chance, amount].compactMap { $0 }
                value = pieces.isEmpty ? nil : pieces.joined(separator: " · ")
            case .wind:
                value = current.windSpeed.map { options.windUnit.format($0) }
            case .uv:
                value = current.uvIndex?.formatted(.number.precision(.fractionLength(0...1)))
            case .humidity:
                value = current.humidity.map { "\($0)%" }
            case .airQuality:
                value = airQuality?.index(for: options.airQualityScale).map {
                    "\($0) \(options.airQualityScale == .us ? "US" : "EU") AQI"
                }
            case .sunrise:
                value = solarTime(daily.sunrise, at: date)
            case .sunset:
                value = solarTime(daily.sunset, at: date)
            }
            return WeatherReading(detail: detail, value: value ?? "Unavailable")
        }
    }

    private func solarTime(_ timestamps: [TimeInterval?]?, at date: Date) -> String? {
        guard let day = dayIndex(at: date), let timestamps, timestamps.indices.contains(day),
              let time = timestamps[day] else { return nil }
        return Date(timeIntervalSince1970: time).formatted(
            Date.FormatStyle(timeZone: timeZone).hour(.defaultDigits(amPM: .abbreviated)).minute(.twoDigits)
        )
    }
}

struct WeatherDetails: View {
    let readings: [WeatherReading]
    let size: ActivitySize
    let open: () -> Void

    var body: some View {
        if !readings.isEmpty {
            ViewThatFits(in: .horizontal) {
                row(readings.count)
                row(size == .half ? 2 : 4)
                row(0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ limit: Int) -> some View {
        HStack(spacing: 10) {
            ForEach(readings.prefix(limit)) { reading in
                Label(reading.value, systemImage: reading.detail.symbol)
                    .accessibilityLabel("\(reading.detail.title), \(reading.value)")
                    .help(reading.detail.title)
            }
            if readings.count > limit {
                Button(action: open) {
                    Label("\(readings.count) details", systemImage: "ellipsis.circle")
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, -5)
            }
        }
        .font(.islandCaption)
        .foregroundStyle(Theme.secondary)
        .frame(height: 15)
        .fixedSize()
    }
}

struct WeatherDetailList: View {
    let readings: [WeatherReading]

    var body: some View {
        FadingScroll(bleeds: true) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                ForEach(readings) { reading in
                    GridRow {
                        HStack(spacing: 8) {
                            Image(systemName: reading.detail.symbol).frame(width: 16).accessibilityHidden(true)
                            Text(reading.detail.title)
                        }
                        Text(reading.value)
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }
            .font(.islandBody)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
