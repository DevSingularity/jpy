import SwiftUI

struct WeatherView: View {
    let model: WeatherModel
    let size: ActivitySize
    @State private var choosesPlace = false

    private let tint = ActivityID.weather.tint

    var body: some View {
        Tile {
            VStack(alignment: .leading, spacing: 4) {
                header
                if choosesPlace && model.places.count > 1 {
                    placeMenu
                } else if let report = model.forecast {
                    let hours = report.nextHours(after: model.forecastTime, count: size == .half ? 5 : 8)
                    if size == .full {
                        HStack(spacing: 20) {
                            conditions(report, details: true)
                                .frame(width: 210, alignment: .leading)
                            if !hours.isEmpty {
                                WeatherRange(hours: hours, report: report, unit: model.unit, tint: tint)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        conditions(report, details: false)
                        Spacer(minLength: 0)
                        if !hours.isEmpty {
                            WeatherRange(hours: hours, report: report, unit: model.unit, tint: tint)
                        }
                    }
                } else if model.refreshFailed {
                    Notice(symbol: "cloud.slash", title: "No weather",
                           message: "Could not load the forecast.", actionTitle: "Try again", action: model.refresh)
                } else {
                    Notice(symbol: "cloud", title: "Loading forecast…")
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if model.places.count > 1 {
                Button {
                    choosesPlace.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text(model.place.name).lineLimit(1)
                        Image(systemName: choosesPlace ? "chevron.up" : "chevron.down")
                            .font(.islandCaption)
                            .foregroundStyle(Theme.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose weather place, \(model.place.name)")
                .accessibilityValue(choosesPlace ? "Expanded" : "Collapsed")
            } else if model.isGuess, let choose = model.openSettings {
                Text(model.place.name).lineLimit(1)
                Button("Change", action: choose)
                    .buttonStyle(.plain)
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                    .help("Guessed from your time zone")
                    .accessibilityLabel("Change the city, guessed from your time zone")
            } else {
                Text(model.place.name).lineLimit(1)
            }

            Spacer(minLength: 4)
            if model.refreshFailed && model.forecast != nil {
                Text("Old forecast")
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize()
                    .help("Could not update. This is the last forecast.")
            }

            Button(action: model.refresh) {
                Image(systemName: "arrow.clockwise")
                    .font(.islandTitle)
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isRefreshing)
            .opacity(model.isRefreshing ? 0.45 : 1)
            .help("Refresh weather")
            .accessibilityLabel("Refresh weather")
        }
        .font(.islandTitle)
        .frame(height: 22)
    }

    private var placeMenu: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(model.places) { place in
                    Button {
                        model.selectPlace(place)
                        choosesPlace = false
                    } label: {
                        HStack(spacing: 8) {
                            Text(place.name).font(.islandTitle).lineLimit(1)
                            if !place.region.isEmpty {
                                Text(place.region)
                                    .font(.islandCaption)
                                    .foregroundStyle(Theme.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if place.id == model.place.id {
                                Image(systemName: "checkmark")
                                    .font(.islandBody)
                                    .foregroundStyle(tint)
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(minHeight: 28)
                        .background(place.id == model.place.id ? Theme.raisedHover : Theme.raised,
                                    in: .rect(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(place.id == model.place.id ? .isSelected : [])
                }
            }
        }
    }

    private func conditions(_ report: Forecast, details: Bool) -> some View {
        let current = report.current
        let condition = current.condition
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(model.unit.format(current.temperature, includeUnit: true))
                    .font(.islandHero)
                    .foregroundStyle(tint)
                    .fixedSize()
                    .lineLimit(1)

                VStack(alignment: .leading, spacing: 4) {
                    Label(condition.title, systemImage: condition.symbol)
                        .font(.islandBody)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        if let high = report.daily.high.first ?? nil {
                            limit("arrow.up", "High", high)
                        }
                        if let low = report.daily.low.first ?? nil {
                            limit("arrow.down", "Low", low)
                        }
                    }
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                }
            }
            if details {
                HStack(spacing: 10) {
                    if let apparent = current.apparentTemperature {
                        Text("Feels like \(model.unit.format(apparent))")
                    }
                    if let wind = current.windSpeed {
                        let speed = wind.formatted(.number.precision(.fractionLength(0)))
                        Label("\(speed) km/h", systemImage: "wind")
                    }
                }
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
            }
        }
    }

    private func limit(_ symbol: String, _ label: String, _ value: Double) -> some View {
        let temperature = model.unit.format(value)
        return HStack(spacing: 2) {
            Image(systemName: symbol)
            Text(temperature)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(temperature)")
    }
}
