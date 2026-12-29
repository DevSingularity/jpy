import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct ClipboardSettings: View {
    let model: ClipboardModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section("Clipboard") { Text("Nothing to set up yet") }
    }
}
