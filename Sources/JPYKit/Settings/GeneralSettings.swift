import SwiftUI

struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    @State private var login = LoginItem()

    var body: some View {
        Section {
            LoginToggle(item: login)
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
}

struct GeneralMoreSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            Toggle(isOn: $preferences.values.calmMotion) {
                Text("Calm motion")
                Text("Opens faster and plainer.")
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
