import SwiftUI

struct HUDSettings: View {
    let monitor: HardwareMonitor
    @Bindable var preferences: Preferences
    let openDevices: () -> Void
    /// Replaced in tests, because macOS would really ask.
    var ask: (() -> Void)?
    @State private var preview = "volume"

    private var values: PreferenceValues { preferences.values }

    var body: some View {
        Section {
            Toggle(isOn: Binding { values.showsLevelsInNotch } set: { show($0) }) {
                Text("Show volume and brightness in the notch")
                Text(!values.showsLevelsInNotch ? "Instead of the ones macOS shows. Needs \(AppAccess.system.name)."
                     : values.replacesSystemAlerts ? "Instead of the ones macOS shows." : "macOS shows its own too.")
            }
            if values.replacesSystemAlerts { access }
            Group {
                Toggle("Volume", isOn: $preferences.values.hudOptions.volume)
                Toggle("Display brightness", isOn: $preferences.values.hudOptions.brightness)
                Toggle("Hide the ones macOS shows", isOn: $preferences.values.replacesSystemAlerts)
            }
            .disabled(!values.showsLevelsInNotch)
        }

        HUDPreview(options: values, selection: $preview)

        Section("Other alerts") {
            Toggle("Show when power is plugged in or out", isOn: alert(\.showsChargingHUD))
            Toggle("Low battery alert", isOn: alert(\.hudOptions.lowBattery))
            LabeledContent("Battery alert level") {
                Stepper(value: threshold, in: 5...50) {
                    Text("\(threshold.wrappedValue)%")
                }
                .accessibilityLabel("Battery alert level")
            }
            .disabled(!values.showsHUD || !values.hudOptions.lowBattery)
            Toggle("Keyboard light", isOn: alert(\.hudOptions.keyboardLight))
            LabeledContent("Headphones connecting") { Button("Open Devices", action: openDevices) }
        }

        Section("Appearance") {
            Picker("Alert style", selection: $preferences.values.hudOptions.style) {
                ForEach(HUDStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Alert duration", selection: $preferences.values.hudOptions.duration) {
                ForEach(HUDDuration.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
        .onAppear { monitor.checkAccessibility() }
    }

    /// Everything it takes, with the question of macOS at the moment it is needed.
    func show(_ isOn: Bool) {
        preferences.values.showsLevelsInNotch = isOn
        if isOn, !monitor.accessibilityGranted { (ask ?? monitor.requestAccessibility)() }
    }

    @ViewBuilder
    private var access: some View {
        if !monitor.accessibilityGranted {
            HStack {
                Caution(monitor.access == .chosenApps ? "The keys belong to no app, so jpy needs Override System Protections for them."
                        : AccessMemory.shared.isForgotten ? AccessMemory.explanation
                        : monitor.hasAsked ? AppAccess.system.howTo : "macOS shows its own too until you allow \(AppAccess.system.name).")
                Spacer(minLength: 8)
                Button("Allow", action: ask ?? monitor.requestAccessibility).accessibilityLabel("Allow \(AppAccess.system.name)")
            }
        } else if !monitor.mediaKeyTapAvailable {
            Caution("Could not use the media keys. macOS handles volume and brightness.")
        }
    }

    private func alert(_ path: WritableKeyPath<PreferenceValues, Bool>) -> Binding<Bool> {
        Binding { values.showsHUD && values[keyPath: path] } set: { preferences.values.setAlert(path, $0) }
    }

    private var threshold: Binding<Int> {
        Binding { Int((values.hudOptions.threshold * 100).rounded()) } set: {
            preferences.values.hudOptions.batteryThreshold = $0
        }
    }
}

extension PreferenceValues {
    /// With all alerts off, as one switch could do before, turning on one brings back only that one.
    mutating func setAlert(_ path: WritableKeyPath<PreferenceValues, Bool>, _ isOn: Bool) {
        if isOn, !showsHUD {
            (hudOptions.showsLevels, hudOptions.keyboardLight, hudOptions.headphones, hudOptions.lowBattery, showsChargingHUD) = (false, false, false, false, false)
            showsHUD = true
        }
        self[keyPath: path] = isOn
    }

    /// The one switch somebody needs for it. Turning it off keeps the finer choices.
    var showsLevelsInNotch: Bool {
        get { showsLevels && (hudOptions.volume || hudOptions.brightness) }
        set {
            setAlert(\.hudOptions.showsLevels, newValue)
            guard newValue else { return }
            if !hudOptions.volume, !hudOptions.brightness { (hudOptions.volume, hudOptions.brightness) = (true, true) }
            replacesSystemAlerts = true
        }
    }
}
