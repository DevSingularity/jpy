import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct SystemSettings: View {
    let model: SystemModel
    @Bindable var preferences: Preferences

    var body: some View {
        EmptyView()
    }
}
