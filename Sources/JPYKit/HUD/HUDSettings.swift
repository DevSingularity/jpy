import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct HUDSettings: View {
    let monitor: HardwareMonitor
    @Bindable var preferences: Preferences

    var body: some View {
        Section("Alerts") {
            Toggle("Show volume and brightness", isOn: $preferences.values.showsHUD)
            Toggle("Show when power is connected", isOn: $preferences.values.showsChargingHUD)
        }
    }
}
