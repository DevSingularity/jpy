import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct ShelfSettings: View {
    let model: ShelfModel
    @Bindable var preferences: Preferences
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            ConfirmingPicker(title: "Remove items after",
                             options: [(1, "1 day"), (7, "1 week"), (30, "1 month"), (0, "Never")],
                             selection: $preferences.values.shelfOptions.clearsAfterDays,
                             removals: { model.items.expired(afterDays: $0, now: .now).count }, noun: ("older item", "older items"))
            Toggle("Keep items after dragging them out", isOn: $preferences.values.shelfOptions.keepsAfterDragOut)
            Toggle(isOn: $preferences.values.shelfOptions.alwaysCopies) {
                Text("Always copy")
                Text("Otherwise a file you drag out moves, as in Finder. ⌥ copies it, and so does another disk unless you hold ⌘.")
            }
            if model.onDrag != nil {
                Picker(selection: $preferences.values.shelfOptions.opensOnDrag) {
                    ForEach(ShelfOpening.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Open while dragging")
                    Text("Shake a file or link and the shelf opens beside the pointer. Always opens it in the notch as soon as you drag.")
                }
            }
        } footer: {
            SectionNote("jpy never deletes your files. Only copies it keeps for itself, such as a photo from Photos, are deleted when you remove them. Dragged out, those are always copied, and stay on the shelf until they have arrived in a folder.")
        }
        Section {
            Toggle(isOn: $preferences.values.shelfOptions.showsDownloads) {
                Text("Show downloads")
                Text("macOS then asks once if jpy may see your Downloads folder.")
            }
            if model.downloads.isRefused {
                LabeledContent {
                    Button("Open System Settings") { openURL(DownloadsOffCard.page) }
                } label: {
                    Text("Not allowed yet")
                    Text("Turn on Downloads for jpy in Files & Folders.")
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.downloads.lookAgain() }
            }
        } footer: {
            SectionNote("While something downloads, the notch shows how far it is. The last \(Downloads.kept) finished files wait on the shelf. jpy reads what browsers tell macOS, so a program that tells nothing stays unseen.")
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
