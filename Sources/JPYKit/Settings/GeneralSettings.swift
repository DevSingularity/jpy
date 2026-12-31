import SwiftUI

/// The front door: is everything fine, then what people come for, then how the notch behaves, and last what is kept.
struct GeneralSettings: View {
    let services: Services
    let navigation: SettingsNavigation
    @Bindable private var preferences: Preferences
    @State private var login: LoginItem
    @State private var status: JPYStatus

    init(services: Services, navigation: SettingsNavigation, access: WelcomeAccess? = nil, login: LoginItem? = nil) {
        (self.services, self.navigation, preferences) = (services, navigation, services.preferences)
        let login = login ?? LoginItem(isDemo: services.isDemo)
        _login = State(initialValue: login)
        _status = State(initialValue: JPYStatus(services: services, access: access, login: login))
    }

    var body: some View {
        StatusSettings(status: status, services: services) { navigation.section = $0 }
        Section {
            LoginToggle(item: login)
            UpdateSettings(model: services.updates, preferences: preferences, isDemo: services.isDemo)
        } footer: {
            SectionNote("Looking for a new version shows GitHub your IP address, and nothing else about you. jpy never installs it for you.")
        }
        FeedbackSettings { services.openFeedback?(nil) }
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
        } header: {
            Text("Opening")
        } footer: {
            SectionNote("A click or a two-finger swipe down always opens the notch, and a swipe up closes it. You feel a light tap when it opens. The closed notch grows when you drag a file close to it, so it is easier to hit.")
        }
        Section {
            Picker("Show on", selection: $preferences.values.display) {
                Text("Display with a notch").tag(DisplayChoice.notch)
                Text("Main display").tag(DisplayChoice.main)
                Text("Every display").tag(DisplayChoice.every)
            }
            Toggle("Hide in full screen", isOn: $preferences.values.hidesInFullscreen)
            Toggle("Except meetings and timers", isOn: $preferences.values.showsAlertsInFullscreen).disabled(!preferences.values.hidesInFullscreen)
            Toggle(isOn: $preferences.values.tucksAway) {
                Text("Tuck away when empty")
                Text("On a display without a camera, leaves a thin line at the top edge to point at.")
            }
        } header: {
            Text("Displays")
        } footer: {
            SectionNote("In full screen, jpy comes back when a call or a meeting starts, and when a timer ends. It stays away during films and slides, and while macOS says the screen is recorded or shared.")
        }
        BackupSettings(services: services)
        DataSettings(services: services)
    }
}
