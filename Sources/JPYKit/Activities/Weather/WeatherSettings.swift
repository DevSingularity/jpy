import SwiftUI

struct WeatherSettings: View {
    let model: WeatherModel
    @Bindable var preferences: Preferences
    @State private var city = ""
    @State private var searchAttempt = 0
    @State private var search: SearchState = .idle

    private enum SearchState {
        case idle, searching, results([Place]), failed
    }

    private struct SearchRequest: Equatable {
        var city: String
        var attempt: Int
    }

    var body: some View {
        Section("Places") {
            Picker("Current place", selection: selection) {
                ForEach(model.places) { place in
                    Text(model.displayName(for: place)).tag(place.id)
                }
            }
            ForEach(model.places) { place in
                HStack {
                    WeatherPlaceName(model: model, place: place)
                    Spacer()
                    placeButton("Move \(place.name) up", symbol: "chevron.up") { model.movePlace(place, by: -1) }
                        .disabled(place.id == model.places.first?.id)
                    placeButton("Move \(place.name) down", symbol: "chevron.down") { model.movePlace(place, by: 1) }
                        .disabled(place.id == model.places.last?.id)
                    Button {
                        model.removePlace(place)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(place.name)")
                    .help("Remove \(place.name)")
                    .disabled(model.places.count == 1)
                }
            }
            TextField("Add a place", text: $city, prompt: Text("City"))
            switch search {
            case .idle: EmptyView()
            case .searching: Text("Searching…").foregroundStyle(.secondary)
            case .failed:
                LabeledContent("Could not search for places") {
                    Button("Try again") { searchAttempt += 1 }
                }
            case .results(let results):
                if results.isEmpty {
                    Text("No matching places.").foregroundStyle(.secondary)
                }
                ForEach(results) { place in
                    HStack {
                        cityLabel(place)
                        Spacer()
                        if model.places.contains(where: { $0.id == place.id }) {
                            Text("Saved").foregroundStyle(.secondary)
                        } else {
                            Button("Add") {
                                model.addPlace(place)
                                city = ""
                            }
                            .accessibilityLabel("Add \(place.name)")
                        }
                    }
                }
            }
        }
        .task(id: SearchRequest(city: city, attempt: searchAttempt)) { await searchCities(city) }

        Section {
            Picker("Temperature", selection: $preferences.values.temperatureUnit) {
                Text("Celsius (°C)").tag(TemperatureUnit.celsius)
                Text("Fahrenheit (°F)").tag(TemperatureUnit.fahrenheit)
            }
            Picker("Default forecast", selection: $preferences.values.weatherOptions.period) {
                ForEach(WeatherPeriod.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("What shows while closed", selection: $preferences.values.weatherOptions.closed) {
                ForEach(WeatherClosedDisplay.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Jacket when it feels colder than", selection: $preferences.values.weatherOptions.jacketBelow) {
                ForEach(WeatherAdvice.jacketChoices, id: \.self) { Text(preferences.values.temperatureUnit.format(Double($0))).tag($0) }
            }
        } header: {
            Text("Forecast")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                Link("Air quality data by CAMS", destination: URL(string: "https://atmosphere.copernicus.eu/")!)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        MoreSettings {
            Section("Details") {
                ForEach(WeatherDetail.allCases, id: \.self) { detail in
                    Toggle(detail.title, systemImage: detail.symbol, isOn: detailShown(detail))
                }
            }
            Section("Units") {
                Picker("Wind speed", selection: $preferences.values.weatherOptions.windUnit) {
                    ForEach(WeatherWindUnit.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Rain amount", selection: $preferences.values.weatherOptions.rainUnit) {
                    ForEach(WeatherRainUnit.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Air quality index", selection: $preferences.values.weatherOptions.airQualityScale) {
                    ForEach(WeatherAirQualityScale.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        }
    }

    private func placeButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .accessibilityLabel(label)
            .help(label)
    }

    private func detailShown(_ detail: WeatherDetail) -> Binding<Bool> {
        Binding { preferences.values.weatherOptions.details.contains(detail) } set: { shown in
            let current = preferences.values.weatherOptions.details
            preferences.values.weatherOptions.details = WeatherDetail.allCases.filter { item in
                item == detail ? shown : current.contains(item)
            }
        }
    }

    private var selection: Binding<String> {
        Binding { model.place.id } set: { id in
            if let place = model.places.first(where: { $0.id == id }) { model.selectPlace(place) }
        }
    }

    private func cityLabel(_ place: Place) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(place.name)
            if !place.region.isEmpty {
                Text(place.region).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func searchCities(_ input: String) async {
        guard !model.isDemo, !Task.isCancelled else { return }
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            search = .idle
            return
        }
        search = .searching
        do {
            try await Task.sleep(for: .milliseconds(350))
            let matches = try await OpenMeteo.search(query)
            guard !Task.isCancelled, input == city else { return }
            search = .results(matches)
        } catch {
            guard !Task.isCancelled, input == city else { return }
            search = .failed
        }
    }
}

private struct WeatherPlaceName: View {
    let model: WeatherModel
    let place: Place
    @State private var name: String

    init(model: WeatherModel, place: Place) {
        self.model = model
        self.place = place
        _name = State(initialValue: model.displayName(for: place))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Edit \(place.name)", text: $name, prompt: Text(place.name))
                // A form puts a field's label on the left and its text on the right.
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .textFieldStyle(.plain)
                .onChange(of: name) { _, value in model.setName(value, for: place) }
            let parts = model.displayName(for: place) == place.name ? [place.region] : [place.name, place.region]
            Text(parts.filter { !$0.isEmpty }.joined(separator: ", "))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
