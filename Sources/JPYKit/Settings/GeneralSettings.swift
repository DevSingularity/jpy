import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Section {
            Toggle("Open at login", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, enabled in setLoginItem(enabled) }
            if let loginError { Caution(loginError, isError: true) }
            Picker("Show on", selection: $preferences.values.display) {
                Text("Display with a notch").tag(DisplayChoice.notch)
                Text("Main display").tag(DisplayChoice.main)
                Text("Every display").tag(DisplayChoice.every)
            }
            Toggle("Hide in full screen", isOn: $preferences.values.hidesInFullscreen)
        }
        Section {
            Toggle("Open on hover", isOn: $preferences.values.opensOnHover)
            LabeledContent("Hover delay") {
                HStack {
                    Slider(value: $preferences.values.hoverDelay, in: 0...1).frame(minWidth: 80, maxWidth: 160).accessibilityLabel("Hover delay")
                    Text("\(preferences.values.hoverDelay, format: .number.precision(.fractionLength(2))) s").monospacedDigit().fixedSize()
                }
            }
            .disabled(!preferences.values.opensOnHover)
        } footer: {
            SectionNote("A click or a two-finger swipe down always works.")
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

struct GeneralMoreSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            Toggle(isOn: $preferences.values.calmMotion) {
                Text("Calm motion")
                Text("Opens without a bounce.")
            }
            LabeledContent {
                Stepper("\(Int(preferences.values.notchHeightAdjustment)) pt", value: $preferences.values.notchHeightAdjustment, in: -6...12)
            } label: {
                Text("Extra height")
                Text("Below the camera, on displays with a notch.")
            }
            LabeledContent("Height without a notch") {
                Stepper("\(Int(preferences.values.flatHeight)) pt", value: $preferences.values.flatHeight, in: 22...44)
            }
        }
    }
}
