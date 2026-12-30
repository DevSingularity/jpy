import SwiftUI

struct PullsSettings: View {
    let model: PullsModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            TextField("Owners or repositories", text: Binding {
                model.scopeText
            } set: {
                preferences.values.pullsOptions.scope = $0
            })
            Toggle("Hide drafts", isOn: $preferences.values.pullsOptions.hideDrafts)
            Toggle("Hide bots", isOn: $preferences.values.pullsOptions.hideBots)
            Picker("Order", selection: $preferences.values.pullsOptions.order) {
                ForEach(PullsOptions.Order.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Pull requests")
        } footer: {
            SectionNote("Enter owners or owner/repository names separated by commas. Leave blank for all repositories your GitHub token can read.")
        }
        Section {
            Picker("Beside the camera", selection: $preferences.values.pullsOptions.closed) {
                ForEach(PullsOptions.Closed.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle(isOn: $preferences.values.pullsOptions.saysWhenChecksFinish) {
                Text("Say when checks finish")
                Text("On your own pull requests, while the component is open or shown beside the camera.")
            }
        } footer: {
            SectionNote("Failing checks counts only your pull requests. Both need a token that can read checks. Connect or replace your GitHub token under Connections.")
        }
    }
}
