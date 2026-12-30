import SwiftUI

/// A form section. `isDemo` keeps pictures and the demo off the network.
struct UpdateSettings: View {
    let model: UpdateModel
    @Bindable var preferences: Preferences
    var isDemo = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            LabeledContent {
                Button(model.isChecking ? "Checking" : "Check for updates") { Task { await model.check() } }
                    .disabled(model.isChecking || isDemo)
            } label: {
                Text(model.current.map { "Version \($0.description)" } ?? "Development build")
                if let status { Text(status) }
            }
            if let release = model.available ?? (model.current == nil ? model.newest : nil) { newer(release) }
            Toggle("Check once a week", isOn: $preferences.values.checksForUpdates)
        } footer: {
            SectionNote("GitHub sees your IP address, and nothing else about you. Updates are never installed for you.")
        }
    }

    private var status: String? {
        if let failure = model.failure { return failure.message }
        guard model.available == nil, model.current != nil, model.newest != nil else { return nil }
        return "This is the newest version."
    }

    @ViewBuilder
    private func newer(_ release: Release) -> some View {
        LabeledContent {
            Button("Open the release page") { openURL(release.page) }
        } label: {
            Text("Version \(release.version.description) is out")
            Text("Quit jpy, then drag the new one to Applications.")
        }
        if !release.notes.isEmpty {
            ScrollView {
                Text(verbatim: release.notes).font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 140)
        }
    }
}
