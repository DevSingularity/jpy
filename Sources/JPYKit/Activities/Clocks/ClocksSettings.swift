import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct ClocksSettings: View {
    let model: ClocksModel
    @Bindable var preferences: Preferences
    @State private var query = ""

    var body: some View {
        Section {
            ForEach(model.places) { place in
                PlaceEditor(model: model, place: place)
            }
            TextField("Add a city", text: $query, prompt: Text("Mumbai, India or PST"))
                .onSubmit { if let first = results.first { add(first) } }
            ForEach(results) { option in
                Button { add(option) } label: {
                    LabeledContent { Text(model.previewTime(for: option)) } label: {
                        Text(option.city)
                        Text(option.region)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add \(option.city), \(option.region)")
            }
            if query.trimmed != nil, results.isEmpty {
                Text("No city found. Add a bigger one nearby and rename it.").foregroundStyle(.secondary)
            }
        } header: { Text("Clocks") } footer: {
            SectionNote("Names stay on this Mac. Copies use the city.")
        }
        Section {
            slotPicker("Left of the camera", $preferences.values.clocksOptions.closedLeft)
            slotPicker("Right of the camera", $preferences.values.clocksOptions.closedRight)
        } header: { Text("While closed") } footer: {
            if let closedNote { SectionNote("\(closedNote)") }
        }
        .disabled(!preferences.values.showsWhileClosed(.clocks))
        Section {
            Picker("Time format", selection: $preferences.values.clocksOptions.timeFormat) {
                Text("Same as this Mac").tag(ClocksOptions.TimeFormat.system)
                Text("12 hour").tag(ClocksOptions.TimeFormat.twelve)
                Text("24 hour").tag(ClocksOptions.TimeFormat.twentyFour)
            }
        }
        MoreSettings {
            Section("You") {
                TextField("City", text: $preferences.values.clocksOptions.homeName, prompt: Text(ClockZones.displayCity(for: model.localTimeZone.identifier)))
                LabelField(label: $preferences.values.clocksOptions.homeLabel, prompt: ClockPlace(zone: model.home.zone, city: model.home.city).closedLabel)
                HoursEditor(hours: $preferences.values.clocksOptions.homeHours, format: model.format)
            }
            Section {
                Picker("Whole page opens with", selection: fullView) {
                    Text("Planner").tag(ClocksOptions.FullView.planner)
                    Text("All clocks").tag(ClocksOptions.FullView.list)
                }
                if !model.uses24Hour {
                    Toggle("Show AM and PM while closed", isOn: $preferences.values.clocksOptions.closedShowsPeriod)
                }
            }
        }
    }

    private var results: [ClockZoneOption] {
        query.trimmed == nil ? [] : ClockZones.search(query, excluding: Set(model.places.map(\.id)), limit: 4)
    }

    private var closedNote: String? {
        guard preferences.values.showsWhileClosed(.clocks) else { return nil }
        guard let item = model.compact else { return "Nothing shows. Both sides are empty." }
        return "Shows \([item.leading, item.text].compactMap { $0 }.joined(separator: " and "))."
    }

    private var fullView: Binding<ClocksOptions.FullView> {
        Binding { model.options.fullView } set: {
            model.options.fullView = $0
            model.fullViewForNow = nil
        }
    }

    private func add(_ option: ClockZoneOption) {
        model.add(option.place)
        query = ""
    }

    private func slotPicker(_ title: String, _ slot: Binding<ClosedSlot>) -> some View {
        Picker(title, selection: slot) {
            Text("Next clock in the list").tag(ClosedSlot.automatic)
            Text("Nothing").tag(ClosedSlot.nothing)
            Divider()
            Text("You, \(model.home.displayName)").tag(ClosedSlot.you)
            ForEach(model.places) { Text($0.displayName).tag(ClosedSlot.place($0.id)) }
        }
    }
}

private struct PlaceEditor: View {
    let model: ClocksModel
    let place: ClockPlace

    var body: some View {
        DisclosureGroup {
            TextField("Name", text: name, prompt: Text(place.city))
            LabelField(label: Binding { place.label ?? "" } set: { change(\.label, $0.trimmed == nil ? nil : $0) },
                       prompt: ClockLabel.automatic(name: place.customName, city: place.city))
            HoursEditor(hours: Binding { place.workingHours } set: { change(\.hours, $0) }, format: model.format)
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(place.displayName).lineLimit(1)
                    if place.customName != nil { Text(place.city).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                button("Move \(place.displayName) up", "chevron.up") { model.move(place.id, by: -1) }
                    .disabled(place.id == model.places.first?.id)
                button("Move \(place.displayName) down", "chevron.down") { model.move(place.id, by: 1) }
                    .disabled(place.id == model.places.last?.id)
                button("Remove \(place.displayName)", "minus.circle") { model.remove(place.id) }
            }
        }
    }

    private var name: Binding<String> {
        Binding { place.name ?? "" } set: { change(\.name, $0.trimmed == nil ? nil : $0) }
    }

    private func change<Value>(_ path: WritableKeyPath<ClockPlace, Value>, _ value: Value) {
        var changed = place
        changed[keyPath: path] = value
        model.update(changed)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).buttonStyle(.borderless).help(title)
    }
}

private struct LabelField: View {
    @Binding var label: String
    let prompt: String

    var body: some View {
        TextField("Short label", text: Binding { label } set: { label = ClockLabel.clean($0) }, prompt: Text(prompt))
            .help("Up to \(ClockLabel.limit) characters, shown beside the camera.")
    }
}

private struct HoursEditor: View {
    @Binding var hours: WorkingHours
    let format: ClockFormat

    var body: some View {
        Toggle("Has working hours", isOn: Binding { !hours.isOff } set: { hours = $0 ? WorkingHours() : .off })
        if !hours.isOff {
            LabeledContent("Working hours") {
                HStack {
                    picker("Start", $hours.start, excluding: hours.end)
                    Text("to")
                    picker("End", $hours.end, excluding: hours.start)
                }
            }
        }
    }

    private func picker(_ title: String, _ minute: Binding<Int>, excluding other: Int) -> some View {
        Picker(title, selection: minute) {
            ForEach(Array(stride(from: 0, to: 1440, by: 30)).filter { $0 != other }, id: \.self) { Text(format.time(minute: $0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
    }
}
