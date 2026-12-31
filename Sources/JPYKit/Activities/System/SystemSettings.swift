import SwiftUI

struct SystemSettings: View {
    let model: SystemModel
    @Bindable var preferences: Preferences
    @State private var warningReading = SystemResource.cpu

    private var options: SystemOptions { preferences.values.systemOptions }
    private var editingWarning: SystemResource {
        options.readings.contains(warningReading) ? warningReading : options.first
    }

    var body: some View {
        readingsSection
        closedSection
        MoreSettings {
            displaySection
            warningsSection
        }
    }

    private var readingsSection: some View {
        Section("Readings") {
            ForEach(Array(options.ordered.enumerated()), id: \.element) { index, resource in
                HStack {
                    Toggle(isOn: visibility(resource)) {
                        Label(resource.title, systemImage: resource.symbol)
                    }
                    .disabled(options.readings == [resource])
                    Spacer()
                    moveButton(resource, by: -1, disabled: index == 0)
                    moveButton(resource, by: 1, disabled: index == options.ordered.count - 1)
                }
            }
        }
    }

    private var displaySection: some View {
        Section("Display") {
            Picker("Open to", selection: Binding(get: { options.first }, set: { preferences.values.systemOptions.opensTo = $0 })) {
                ForEach(options.readings) { Text($0.title).tag($0) }
            }
            Picker("Refresh every", selection: $preferences.values.systemOptions.refresh) {
                ForEach(SystemRefresh.allCases, id: \.self) { pace in
                    Text("\(pace.seconds) seconds").tag(pace)
                }
            }
            Picker("Network units", selection: $preferences.values.systemOptions.networkUnit) {
                ForEach(SystemNetworkUnit.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Top apps", selection: Binding(get: { options.topApps }, set: { preferences.values.systemOptions.appCount = $0 })) {
                Text("Hidden").tag(0)
                ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
            }
        }
    }

    private var closedSection: some View {
        Section {
            Picker("Right of the camera", selection: rightReading) {
                ForEach(options.readings) { Text($0.title).tag($0) }
            }
            Picker("Left of the camera", selection: Binding(get: { options.left }, set: { preferences.values.systemOptions.closedLeft = $0 })) {
                Text("None").tag(SystemResource?.none)
                ForEach(options.readings.filter { $0 != options.right }) { Text($0.title).tag(Optional($0)) }
            }
        } header: {
            Text("Closed notch")
        } footer: {
            if !preferences.values.showsWhileClosed(.system) {
                SectionNote("Turn on While closed above to show these readings.")
            } else {
                SectionNote("Both readings appear when System leads the closed notch. Change its priority under Pages.")
            }
        }
    }

    private var warningsSection: some View {
        Section("Warnings") {
            Picker("Reading to highlight", selection: warningSelection) {
                ForEach(options.readings) { Text($0.title).tag($0) }
            }
            Toggle("Highlight high readings", isOn: warningEnabled)
            LabeledContent("Warning level") {
                TextField("Warning level", value: warningThreshold, format: .number)
                    .labelsHidden()
                    .accessibilityLabel("Warning level")
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                Text(options.thresholdScale(for: editingWarning).unit)
                    .foregroundStyle(.secondary)
            }
            .disabled(options.warnings[editingWarning.rawValue] == nil)
        }
    }

    private func visibility(_ resource: SystemResource) -> Binding<Bool> {
        Binding { options.readings.contains(resource) } set: {
            preferences.values.systemOptions.setShown(resource, $0)
        }
    }

    private func moveButton(_ resource: SystemResource, by offset: Int, disabled: Bool) -> some View {
        let up = offset < 0
        let label = "Move \(resource.title) \(up ? "up" : "down")"
        return Button {
            preferences.values.systemOptions.move(resource, by: offset)
        } label: {
            Image(systemName: up ? "chevron.up" : "chevron.down")
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .help(label)
        .disabled(disabled)
    }

    private var rightReading: Binding<SystemResource> {
        Binding { options.right } set: { resource in
            var updated = options
            updated.closedRight = resource
            if updated.closedLeft == resource { updated.closedLeft = nil }
            preferences.values.systemOptions = updated
        }
    }

    private var warningSelection: Binding<SystemResource> {
        Binding { editingWarning } set: {
            warningReading = $0
            model.resource = $0
        }
    }

    private var warningEnabled: Binding<Bool> {
        Binding { options.warnings[editingWarning.rawValue] != nil } set: { enabled in
            let resource = editingWarning
            let scale = options.thresholdScale(for: resource)
            preferences.values.systemOptions.warnings[resource.rawValue] = enabled ? scale.defaultValue * scale.divisor : nil
            model.resource = resource
        }
    }

    private var warningThreshold: Binding<Double> {
        Binding {
            let scale = options.thresholdScale(for: editingWarning)
            return (options.warnings[editingWarning.rawValue] ?? (scale.defaultValue * scale.divisor)) / scale.divisor
        } set: { value in
            guard value.isFinite, value > 0 else { return }
            let resource = editingWarning
            let bounded = resource == .cpu || resource == .memory ? min(value, 100) : value
            let threshold = bounded * options.thresholdScale(for: resource).divisor
            guard threshold.isFinite, threshold > 0 else { return }
            preferences.values.systemOptions.warnings[resource.rawValue] = threshold
        }
    }
}
