import SwiftUI

/// Section on every component's page. Lives inside a grouped Form.
struct StandaloneSettings: View {
    let activity: ActivityID
    let quick: QuickModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            ShortcutRecorder(.component(activity), title: "Shortcut", quick: quick, preferences: $preferences)
            if let link = activity.link {
                LabeledContent("Link", value: link.absoluteString).textSelection(.enabled)
            }
        } header: { Text("In its own window") } footer: {
            let press = "Opens \(activity.title) without a place in the notch. Press the shortcut again to close it."
            SectionNote(activity.link == nil ? "\(press)" : "\(press) The link does the same from Shortcuts and scripts, but only opens.")
        }
    }
}
