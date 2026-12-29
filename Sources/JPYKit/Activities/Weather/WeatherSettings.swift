import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct WeatherSettings: View {
    let model: WeatherModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section("Weather") { Text("Nothing to set up yet") }
    }
}
