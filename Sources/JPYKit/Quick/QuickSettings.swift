import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct QuickSettings: View {
    let model: QuickModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section("Search") { Text("Nothing to set up yet") }
    }
}
