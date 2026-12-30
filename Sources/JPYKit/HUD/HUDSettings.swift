import SwiftUI

struct HUDSettings: View {
    let monitor: HardwareMonitor
    @Bindable var preferences: Preferences
    @State private var preview = "volume"

    var body: some View {
        HUDPreview(options: preferences.values, selection: $preview)

        Section("Alerts") {
            Toggle("Show hardware alerts", isOn: $preferences.values.showsHUD)
            Group {
                Toggle(isOn: $preferences.values.hudOptions.showsLevels) {
                    Text("Show volume and brightness")
                    if preferences.values.hudOptions.showsLevels && !preferences.values.replacesSystemAlerts {
                        Text("macOS also shows alerts until Replace system alerts is on.")
                    }
                }
                Group {
                    Toggle("Volume", isOn: $preferences.values.hudOptions.volume)
                    Toggle("Display brightness", isOn: $preferences.values.hudOptions.brightness)
                }
                .disabled(!preferences.values.hudOptions.showsLevels)
                Toggle("Keyboard light", isOn: $preferences.values.hudOptions.keyboardLight)
                Toggle("Headphones", isOn: $preferences.values.hudOptions.headphones)
            }
            .disabled(!preferences.values.showsHUD)
        }

        Section("Battery") {
            Toggle("Show when power is plugged in or out", isOn: $preferences.values.showsChargingHUD)
                .disabled(!preferences.values.showsHUD)
            Toggle("Low battery alert", isOn: $preferences.values.hudOptions.lowBattery)
                .disabled(!preferences.values.showsHUD)
            LabeledContent("Battery alert level") {
                Stepper(value: threshold, in: 5...50) {
                    Text("\(threshold.wrappedValue)%")
                }
                .accessibilityLabel("Battery alert level")
            }
            .disabled(!preferences.values.showsHUD || !preferences.values.hudOptions.lowBattery)
        }

        Section("Appearance") {
            Picker("Alert style", selection: $preferences.values.hudOptions.style) {
                ForEach(HUDStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Alert duration", selection: $preferences.values.hudOptions.duration) {
                ForEach(HUDDuration.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }

        Section {
            Toggle("Replace system alerts", isOn: $preferences.values.replacesSystemAlerts)

            LabeledContent(AppAccess.system.name, value: monitor.accessibilityGranted ? "Granted" : monitor.access == .chosenApps ? "Chosen apps only" : "Not granted")
            if !monitor.accessibilityGranted {
                Button("Allow", action: monitor.requestAccessibility)
                if monitor.access == .chosenApps { Caution("The keys belong to no app, so jpy needs Override System Protections for them.") }
                if AccessMemory.shared.isForgotten { Caution(AccessMemory.explanation) }
            } else if preferences.values.replacesSystemAlerts && !monitor.mediaKeyTapAvailable {
                Caution("Could not use the media keys. macOS handles volume and brightness.")
            }
        } footer: {
            SectionNote("\(AppAccess.system.name) access lets jpy handle volume and brightness keys.")
        }
        .onAppear { monitor.checkAccessibility() }
    }

    private var threshold: Binding<Int> {
        Binding { Int((preferences.values.hudOptions.threshold * 100).rounded()) } set: {
            preferences.values.hudOptions.batteryThreshold = $0
        }
    }
}
