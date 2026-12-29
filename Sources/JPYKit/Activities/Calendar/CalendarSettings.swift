import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct CalendarSettings: View {
    let model: CalendarModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section("Calendar") { Text("Nothing to set up yet") }
    }
}
