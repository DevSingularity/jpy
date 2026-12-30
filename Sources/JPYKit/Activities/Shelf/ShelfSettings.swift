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
                Picker(selection: $preferences.values.shelfOptions.opensOnDrag) {
                    ForEach(ShelfOpening.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Open while dragging")
                    Text("Shake a file or link and the shelf opens beside the pointer. Always opens it in the notch as soon as you drag.")
                }
            }
        } footer: {
            SectionNote("Your files stay where they are. Only copies jpy keeps for itself are deleted, never zips or pictures in the jpy folder in Pictures. When you drag such a copy out, it stays on the shelf until it has arrived in a folder.")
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
