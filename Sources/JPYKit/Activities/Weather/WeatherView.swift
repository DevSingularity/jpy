import SwiftUI

struct WeatherView: View {
    let model: WeatherModel
    let size: ActivitySize
    @FocusState private var focusedPlace: String?

    private let tint = ActivityID.weather.tint

    var body: some View {
        Tile {
            VStack(alignment: .leading, spacing: 2) {
                header
                if choosesPlace && model.places.count > 1 {
                    placeMenu
                } else if let report = model.forecast {
                    let readings = report.readings(options: model.options, airQuality: model.airQuality, at: model.forecastTime)
                    if showsDetails && !readings.isEmpty {
                        WeatherDetailList(readings: readings)
                    } else {
                        // More than these need the whole width.
                        let sitsBelow = size == .half || readings.count > 3
                        if size == .full {
                            HStack(alignment: .bottom, spacing: 20) {
                                VStack(alignment: .leading, spacing: 4) {
                                    wholePageConditions(report)
                                    if !sitsBelow { WeatherDetails(readings: readings, size: size) { model.list = .details } }
                                }
                                .frame(width: 250, alignment: .leading)
                                VStack(alignment: .leading, spacing: 0) {
                                    if let advice = model.advice { WeatherAdviceLine(advice: advice, report: report, unit: model.unit).padding(.top, sitsBelow ? -6 : 0)}
                                    Spacer(minLength: 0)
                                    forecastRange(report)
                                }
                            }
                            .frame(maxHeight: .infinity, alignment: .bottom)
                        } else {
                            conditions(report).frame(height: 41)
                            Spacer(minLength: 0)
                            forecastRange(report)
                        }
                        if sitsBelow { WeatherDetails(readings: readings, size: size) { model.list = .details } }
                    }
                } else if model.refreshFailed {
                    Notice(symbol: "cloud.slash", title: "Could not load the forecast",
                           message: "Check your internet connection.", actionTitle: "Try again", action: model.refresh)
                } else {
                    Notice(symbol: "cloud", title: "Loading forecast")
                }
            }
            .focusSection()
        }
    }

    private var choosesPlace: Bool { model.list == .places }
    private var showsDetails: Bool { model.list == .details }

    private var header: some View {
        HStack(spacing: 6) {
            if model.places.count > 1 {
                Button {
                    model.list = choosesPlace ? nil : .places
                } label: {
                    HStack(spacing: 6) {
                        Text(model.displayName(for: model.place)).lineLimit(1)
                        Image(systemName: choosesPlace ? "chevron.up" : "chevron.down")
                            .font(.islandCaption)
                            .foregroundStyle(Theme.secondary)
                    }
                    .frame(height: 24)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose weather place, \(model.displayName(for: model.place))")
                .accessibilityValue(choosesPlace ? "Expanded" : "Collapsed")
            } else if model.isGuess, let choose = model.openSettings {
                Text(model.place.name).lineLimit(1)
                Button(action: choose) {
                    Text("Change").frame(height: 24).contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                    .help("Guessed from your time zone")
                    .accessibilityLabel("Change the city, guessed from your time zone")
            } else {
                Text(model.displayName(for: model.place)).lineLimit(1)
            }

            Spacer(minLength: 4)
            if showsDetails {
                Button { model.list = nil } label: {
                    Text("Done").frame(height: 24).contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .foregroundStyle(tint)
            } else if model.refreshFailed && model.forecast != nil {
                Text("Old forecast")
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize()
                    .help("Could not update. This is the last forecast.")
            } else if model.forecast != nil && !choosesPlace {
                Button {
                    model.setPeriod(model.options.period == .hourly ? .daily : .hourly)
                } label: {
                    Label(model.options.period.title, systemImage: "arrow.left.arrow.right")
                        .font(.islandCaption)
                        .fixedSize()
                        .frame(height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.secondary)
                .help("Switch between hourly and daily forecasts")
            }

            IconButton(symbol: "arrow.clockwise", label: "Refresh weather", action: model.refresh)
                .disabled(model.isRefreshing)
        }
        .font(.islandTitle)
        .tileHeader()
    }

    private var placeMenu: some View {
        FadingScroll(bleeds: true) {
            VStack(spacing: 2) {
                ForEach(model.places) { place in
                    Button {
                        model.selectPlace(place)
                        model.list = nil
                    } label: {
                        HStack(spacing: 8) {
                            Text(model.displayName(for: place)).font(.islandTitle).lineLimit(1)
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
                                    in: .rect(cornerRadius: Theme.tileRadius - Theme.margin, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focused($focusedPlace, equals: place.id)
                    .accessibilityAddTraits(place.id == model.place.id ? .isSelected : [])
                }
            }
            .arrowKeys(through: model.places.map(\.id), focus: $focusedPlace)
        }
    }

    private func conditions(_ report: Forecast) -> some View {
        let current = report.current
        let condition = current.condition
        let day = report.dayIndex(at: model.forecastTime) ?? 0
        let rain = model.options.details.contains(.rain) ? report.rainChange(at: model.forecastTime) : nil
        return HStack(spacing: 10) {
            Text(model.unit.format(current.temperature, includeUnit: true))
                .font(.islandHero)
                .foregroundStyle(tint)
                .fixedSize()
                .contentTransition(.numericText())
                .opticalMargin(model.unit.format(current.temperature))

            VStack(alignment: .leading, spacing: 2) {
                Label(condition.title, systemImage: condition.symbol)
                    .font(.islandBody)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    if report.daily.high.indices.contains(day), let high = report.daily.high[day] {
                        limit("arrow.up", "High", high)
                    }
                    if report.daily.low.indices.contains(day), let low = report.daily.low[day] {
                        limit("arrow.down", "Low", low)
                    }
                }
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
                if size == .half, let rain {
                    Text(rain.sentence).font(.islandCaption).foregroundStyle(tint)
                        .fixedSize(horizontal: true, vertical: false)
                } else if size == .half, let advice = model.advice {
                    Text(advice.sentence(isShort: true, in: report)).font(.islandCaption).foregroundStyle(tint)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }

    private func wholePageConditions(_ report: Forecast) -> some View {
        let current = report.current
        let condition = current.condition
        let day = report.dayIndex(at: model.forecastTime) ?? 0
        let rain = model.options.details.contains(.rain) ? report.rainChange(at: model.forecastTime) : nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Label(condition.title, systemImage: condition.symbol)
                    .font(.islandBody)
                    .lineLimit(1)
                if let rain {
                    Text(rain.sentence).font(.islandCaption).foregroundStyle(tint).fixedSize()
                } else if let apparent = current.apparentTemperature {
                    Text("Feels like \(model.unit.format(apparent))")
                        .font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
                }
            }
            .frame(height: 17)
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text(model.unit.format(current.temperature, includeUnit: true))
                    .font(.islandDisplay)
                    .foregroundStyle(tint)
                    .fixedSize()
                    .contentTransition(.numericText())
                    .opticalMargin(model.unit.format(current.temperature), size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    if report.daily.high.indices.contains(day), let high = report.daily.high[day] {
                        limit("arrow.up", "High", high)
                    }
                    if report.daily.low.indices.contains(day), let low = report.daily.low[day] {
                        limit("arrow.down", "Low", low)
                    }
                }
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
            }
            .frame(height: 64, alignment: .bottom)
        }
    }

    @ViewBuilder
    private func forecastRange(_ report: Forecast) -> some View {
        if model.options.period == .daily {
            let days = report.days(from: model.forecastTime, count: size == .half ? 5 : 7)
            if days.isEmpty {
                Text("Daily forecast unavailable").font(.islandCaption).foregroundStyle(Theme.secondary)
            } else {
                DailyWeatherRange(days: days, report: report, unit: model.unit, tint: tint, size: size)
            }
        } else {
            let hours = report.nextHours(after: model.forecastTime, count: size == .half ? 5 : 7)
            if hours.isEmpty {
                Text("Hourly forecast unavailable").font(.islandCaption).foregroundStyle(Theme.secondary)
            } else {
                WeatherRange(hours: hours, report: report, unit: model.unit, tint: tint, size: size)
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
