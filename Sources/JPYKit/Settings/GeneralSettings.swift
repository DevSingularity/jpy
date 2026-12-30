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
            Toggle("Except calls and timers", isOn: $preferences.values.showsAlertsInFullscreen).disabled(!preferences.values.hidesInFullscreen)
        } footer: {
            SectionNote("In full screen, jpy comes back when a call starts or a timer ends. It stays away during films and slides, and while macOS says the screen is recorded or shared.")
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
            Toggle("Tap the trackpad", isOn: $preferences.values.tapsTrackpad)
            Toggle("Grow for files", isOn: $preferences.values.growsForFiles)
        } footer: {
            SectionNote("A click or a two-finger swipe down always opens the notch, and a swipe up closes it. You feel a light tap when it opens. The closed notch grows when you drag a file close to it, so it is easier to hit.")
        }
    }
}
