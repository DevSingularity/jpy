import SwiftUI

struct WeatherRange: View {
    let hours: [Forecast.Hour]
    let report: Forecast
    let unit: TemperatureUnit
    let tint: Color

    var body: some View {
        VStack(spacing: 3) {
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
            .frame(height: 14)
            .accessibilityHidden(true)

            row { hour in
                Text(report.hourLabel(for: hour.time))
                    .lineLimit(1)
                    .foregroundStyle(Theme.secondary)
            }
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
