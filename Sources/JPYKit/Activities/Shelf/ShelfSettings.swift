import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct ShelfSettings: View {
    let model: ShelfModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            ConfirmingPicker(title: "Clear items after",
                             options: [(1, "1 day"), (7, "1 week"), (30, "1 month"), (0, "Never")],
                             selection: $preferences.values.shelfOptions.clearsAfterDays,
                             removals: { model.items.expired(afterDays: $0, now: .now).count }, noun: ("older item", "older items"))
            Toggle("Keep items after dragging them out", isOn: $preferences.values.shelfOptions.keepsAfterDragOut)
            if model.onDrag != nil {
                Toggle(isOn: $preferences.values.shelfOptions.opensOnDrag) {
                    Text("Open when a drag starts")
                    Text("Files and links, from any app.")
                }
            }
        } footer: {
            SectionNote("Your files stay where they are. Only copies jpy keeps for itself are deleted, never pictures and zips in the jpy folder in Pictures.")
        }
        MoreSettings {
            Section {
                ForEach(ShelfDropAction.allCases) { action in
                    Toggle(action.title, systemImage: action.symbol, isOn: shows(action))
                }
            } header: { Text("Places to drop") } footer: {
                SectionNote("They appear while you drag. Anywhere else keeps the item on the shelf.")
            }
        }
    }

    private func shows(_ action: ShelfDropAction) -> Binding<Bool> {
        Binding { preferences.values.shelfOptions.dropActions.contains(action) } set: { isOn in
            let chosen = preferences.values.shelfOptions.dropActions
            preferences.values.shelfOptions.dropActions = ShelfDropAction.allCases.filter { $0 == action ? isOn : chosen.contains($0) }
        }
    }
}
