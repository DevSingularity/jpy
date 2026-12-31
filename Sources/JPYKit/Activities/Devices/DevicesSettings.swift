import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct DevicesSettings: View {
    let model: DevicesModel
    @Bindable var preferences: Preferences

    private var options: DevicesOptions { preferences.values.devicesOptions }

    var body: some View {
        Section {
            if model.paired.isEmpty {
                Text("Devices you pair with this Mac are listed here.").foregroundStyle(.secondary)
            }
            ForEach(model.paired) { row($0) }
            Toggle(isOn: $preferences.values.devicesOptions.showsCharging) {
                Text("This Mac while it charges")
                Text("The watts of the charger and when the battery is full, once macOS knows it.")
            }
        } header: { Text("Your devices") } footer: {
            SectionNote("Click a name to change it. Half a page fits four, a whole one seven. Without a tick, headphones offer no Connect either. The lowest battery is largest.")
        }
        Section {
            Picker("Low battery", selection: $preferences.values.devicesOptions.warnBelow) {
                ForEach(DevicesOptions.warnings, id: \.self) { Text($0 == 0 ? "Never" : "Below \($0)%").tag($0) }
            }
            Toggle(isOn: $preferences.values.announcesHeadphones) {
                Text("Headphones connecting")
                Text(preferences.values.inUse.contains(.devices) ? "Name and battery, for a moment." : "For a moment. With Devices in the notch, their name and battery too.")
            }
        } header: { Text("Tell me about") } footer: {
            SectionNote("Only devices with a tick. A low battery warns once, and a last time at half that level. Batteries are checked every 15 minutes.")
        }
        Section {
            Picker("What shows while closed", selection: $preferences.values.devicesOptions.closedDevice) {
                Text("Lowest battery").tag(String?.none)
                ForEach(closedChoices, id: \.id) { Text($0.name).tag(Optional($0.id)) }
            }
            Toggle("Only when it is low", isOn: $preferences.values.devicesOptions.closedOnlyWhenLow)
        } header: { Text("While closed") }
        .disabled(!preferences.values.showsWhileClosed(.devices))
    }

    /// Keeps the chosen device in the list after it was unpaired, so the choice stays readable.
    private var closedChoices: [(id: String, name: String)] {
        let devices = model.paired.filter { !options.hidden.contains($0.id) }.map { (id: $0.id, name: options.name(of: $0)) }
        guard let chosen = options.closedDevice, !devices.contains(where: { $0.id == chosen }) else { return devices }
        let name = model.paired.first { $0.id == chosen }.map(options.name) ?? options.names[chosen] ?? "Unpaired device"
        return devices + [(id: chosen, name: name)]
    }

    private func row(_ device: Device) -> some View {
        let name = options.name(of: device)
        return HStack(spacing: 8) {
            Toggle("Show \(name)", isOn: isShown(device)).toggleStyle(.checkbox).labelsHidden()
            Image(systemName: device.symbol).foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
            TextField("Name", text: rename(device), prompt: Text(device.name)).labelsHidden().textFieldStyle(.plain)
            Text(status(device)).foregroundStyle(.secondary).monospacedDigit().fixedSize()
            Button("Move \(name) up", systemImage: "chevron.up") { move(device, by: -1) }
                .labelStyle(.iconOnly)
                .disabled(device.id == model.paired.first?.id)
            Button("Move \(name) down", systemImage: "chevron.down") { move(device, by: 1) }
                .labelStyle(.iconOnly)
                .disabled(device.id == model.paired.last?.id)
        }
        .buttonStyle(.borderless)
    }

    private func status(_ device: Device) -> String {
        guard device.isConnected else { return "Not connected" }
        return device.battery.lowest.map { "\($0)%" } ?? "No battery level"
    }

    private func move(_ device: Device, by offset: Int) {
        preferences.values.devicesOptions.move(device.id, by: offset, in: model.devices)
    }

    private func rename(_ device: Device) -> Binding<String> {
        Binding { options.names[device.id] ?? device.name } set: { preferences.values.devicesOptions.rename(device, to: $0) }
    }

    private func isShown(_ device: Device) -> Binding<Bool> {
        Binding { !options.hidden.contains(device.id) } set: { shown in
            if shown { preferences.values.devicesOptions.hidden.remove(device.id) } else { preferences.values.devicesOptions.hidden.insert(device.id) }
        }
    }
}

extension PreferenceValues {
    /// One switch for both ways to say it: Devices with name and battery, and a plain alert when Devices is not in the notch.
    var announcesHeadphones: Bool {
        get { inUse.contains(.devices) && devicesOptions.announcesHeadphones || showsHUD && hudOptions.headphones }
        set {
            devicesOptions.announcesHeadphones = newValue
            if !newValue { hudOptions.headphones = false } else if !inUse.contains(.devices) { setAlert(\.hudOptions.headphones, true) }
        }
    }
}
