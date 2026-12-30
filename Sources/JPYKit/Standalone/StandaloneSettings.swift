import SwiftUI

/// Section on every component's page. Lives inside a grouped Form.
struct StandaloneSettings: View {
    let activity: ActivityID
    let quick: QuickModel
    @Bindable var preferences: Preferences

    private var shortcut: HotKey? { preferences.values.standaloneOptions.shortcuts[activity] }

    var body: some View {
        Section {
            DisclosureGroup {
                ShortcutRecorder(.component(activity), title: "Shortcut", quick: quick, preferences: $preferences)
                if let link = activity.link {
                    LabeledContent {
                        Text(link.absoluteString).textSelection(.enabled)
                    } label: {
                        Text("Link")
                        Text("Opens it from Shortcuts and scripts.")
                    }
                }
                SectionNote("Opens \(activity.title) without a place in the notch. The shortcut also closes it.")
            } label: {
                HStack {
                    Text("In its own window")
                    Spacer()
                    if let shortcut { Text(shortcut.label).foregroundStyle(.secondary) }
                }
            }
        }
    }
}
