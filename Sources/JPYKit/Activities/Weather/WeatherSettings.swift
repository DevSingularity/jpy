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
                    Text(place.region.isEmpty ? place.name : "\(place.name), \(place.region)").tag(place.id)
                }
            }
            ForEach(model.places) { place in
                HStack {
                    cityLabel(place)
                    Spacer()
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
        }

        Section("Add a place") {
            TextField("City", text: $city, prompt: Text("Search by name"))
            switch search {
            case .idle: EmptyView()
            case .searching: Text("Searching…").foregroundStyle(.secondary)
            case .failed:
                LabeledContent("Couldn’t search for places") {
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
        } footer: {
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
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
