import SwiftUI

struct WeatherRange: View {
    let hours: [Forecast.Hour]
    let report: Forecast
    let unit: TemperatureUnit
    let tint: Color
    let size: ActivitySize

    var body: some View {
        VStack(spacing: 1) {
            row { hour in
                HStack(spacing: 4) {
                    Image(systemName: hour.condition.symbol)
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                    Text(unit.format(hour.temperature))
                        .foregroundStyle(Theme.primary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(report.hourLabel(for: hour.time)), \(hour.condition.title), \(unit.format(hour.temperature))")
            }
            .frame(height: 15)

            Canvas { context, size in
                let temperatures = hours.map(\.temperature)
                guard let low = temperatures.min(), let high = temperatures.max() else { return }
                let step = size.width / CGFloat(hours.count)
                let spread = max(high - low, 1)
                let points = temperatures.enumerated().map { index, temperature in
                    CGPoint(x: (CGFloat(index) + 0.5) * step,
                            y: size.height / 2 - (temperature - (high + low) / 2) / spread * (size.height - 6))
                }
                var line = Path()
                line.addLines(points)
                context.stroke(line, with: .color(tint.opacity(0.65)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                for point in points {
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4)), with: .color(tint))
                }
            }
            .frame(height: size == .full ? 40 : 9)
            .accessibilityHidden(true)

            row { hour in
                Text(report.hourLabel(for: hour.time))
                    .lineLimit(1)
                    .foregroundStyle(Theme.secondary)
            }
            .frame(height: 13)
            .accessibilityHidden(true)
        }
        .font(.islandCaption)
    }

    private func row<Content: View>(@ViewBuilder content: @escaping (Forecast.Hour) -> Content) -> some View {
        HStack(spacing: 0) {
            ForEach(hours) { hour in
                content(hour).frame(maxWidth: .infinity)
            }
        }
    }
}

struct DailyWeatherRange: View {
    let days: [Forecast.Day]
    let report: Forecast
    let unit: TemperatureUnit
    let tint: Color
    let size: ActivitySize

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                let name = day.time.formatted(Date.FormatStyle(timeZone: report.timeZone).weekday(.abbreviated))
                let high = unit.format(day.high)
                let low = unit.format(day.low)
                VStack(spacing: size == .full ? 4 : 0) {
                    Image(systemName: day.condition.symbol)
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(tint)
                        .frame(height: 13)
                    // Side by side, seven days in Fahrenheit run into each other.
                    let limits = size == .full ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 3))
                    limits {
                        Text(high).frame(height: 13)
                        Text(low).foregroundStyle(Theme.secondary).frame(height: 13)
                    }
                    .lineLimit(1)
                    Text(name).foregroundStyle(Theme.secondary).frame(height: 13)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name), \(day.condition.title), high \(high), low \(low)")
            }
        }
        .font(.islandCaption)
    }
}
