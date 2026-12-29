import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Section("Startup") {
            Toggle("Open at login", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, enabled in setLoginItem(enabled) }
            if let loginError { Caution(loginError, isError: true) }
        }
        Section {
            Toggle("Open on hover", isOn: $preferences.values.opensOnHover)
            LabeledContent("Hover delay") {
                HStack {
                    Slider(value: $preferences.values.hoverDelay, in: 0...1).frame(minWidth: 80, maxWidth: 220).accessibilityLabel("Hover delay")
                    Text("\(preferences.values.hoverDelay, format: .number.precision(.fractionLength(2))) s").monospacedDigit().fixedSize()
                }
            }
            .disabled(!preferences.values.opensOnHover)
        } header: { Text("Opening") } footer: {
            SectionNote("You can always click the notch or swipe down on it with two fingers.")
        }
        Section("Behaviour") {
            Toggle("Calm motion", isOn: $preferences.values.calmMotion)
            Toggle("Hide in full screen", isOn: $preferences.values.hidesInFullscreen)
            Picker("Show on", selection: $preferences.values.display) {
                Text("Display with a notch").tag(DisplayChoice.notch)
                Text("Main display").tag(DisplayChoice.main)
                Text("Every display").tag(DisplayChoice.every)
            }
        }
        Section {
            LabeledContent("With a notch") {
                Stepper("\(Int(preferences.values.notchHeightAdjustment)) pt", value: $preferences.values.notchHeightAdjustment, in: -6...12)
            }
            LabeledContent("Without a notch") {
                Stepper("\(Int(preferences.values.flatHeight)) pt", value: $preferences.values.flatHeight, in: 22...44)
            }
        } header: { Text("Height") } footer: {
            SectionNote("The first is added to the camera housing. The second is the whole height on other displays.")
        }
    }

    private func setLoginItem(_ enabled: Bool) {
        guard enabled != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            enabled ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister()
            loginError = nil
        } catch {
            loginError = "Could not change the login item. \(error.localizedDescription)"
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
