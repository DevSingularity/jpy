import SwiftUI

/// Every global shortcut on one page, so what is taken can be seen without opening a component.
struct ShortcutsSettings: View {
    let quick: QuickModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            recorder(.quick)
            recorder(.clipboard)
        } header: { Text("Open") } footer: {
            SectionNote("Shortcuts work in every app. Click one, then press the new keys.")
        }
        Section {
            ForEach(GlobalAction.allCases) { recorder(.act($0)) }
            recorder(.pasteNext)
        } header: { Text("Do at once") } footer: {
            SectionNote("All but the last also work when their component is not in the notch, and cost nothing until you press them. Paste one after another starts with your newest copy, and each press pastes the one before it.")
        }
        ShortcutGroup(title: "Move the front window", actions: WindowAction.allCases.map(HotKeyCenter.Action.window), quick: quick, preferences: preferences,
                      note: preferences.values.inUse.contains(.windows) ? nil : "They work once Windows is on a page or in the header.")
        ShortcutGroup(title: "Capture", actions: CaptureAction.allCases.map(HotKeyCenter.Action.capture), quick: quick, preferences: preferences,
                      note: preferences.values.inUse.contains(.capture) ? nil : "They work once Capture is on a page or in the header.")
        let results = preferences.values.shortcutActions.filter { if case .result = $0 { true } else { false } }
        if !results.isEmpty {
            ShortcutGroup(title: "Results of Search", actions: results, quick: quick, preferences: preferences, note: "Press Command K on a result in Search to add one.")
        }
        ShortcutGroup(title: "Open in a window", actions: ActivityID.library.map(HotKeyCenter.Action.component), quick: quick, preferences: preferences,
                      note: "Press again to close the window. The component does not need a place in the notch.")
        Section {
            LabeledContent("Next or previous control", value: "Tab, Shift Tab")
            LabeledContent("Move in a list, change a value", value: "Arrow keys")
            LabeledContent("Press the control", value: "Space")
            LabeledContent("One step back, then close", value: "Escape")
        } header: { Text("In the open notch") } footer: {
            if !NSApp.isFullKeyboardAccessEnabled {
                SectionNote("Tab reaches buttons once Keyboard navigation is on in System Settings, under Keyboard.")
            }
        }
    }

    private func recorder(_ action: HotKeyCenter.Action) -> some View { ShortcutRecorder(action, quick: quick, preferences: $preferences) }
}

/// Recorded ones first, the rest folded away.
private struct ShortcutGroup: View {
    let title: String
    let actions: [HotKeyCenter.Action]
    let quick: QuickModel
    @Bindable var preferences: Preferences
    var note: LocalizedStringKey?
    @State private var isExpanded = false

    var body: some View {
        let used = actions.filter { preferences.values[shortcut: $0] != nil }, free = actions.filter { !used.contains($0) }
        Section {
            ForEach(used, id: \.self) { ShortcutRecorder($0, quick: quick, preferences: $preferences) }
            if !free.isEmpty {
                DisclosureGroup("\(free.count) without a shortcut", isExpanded: $isExpanded) {
                    ForEach(free, id: \.self) { ShortcutRecorder($0, quick: quick, preferences: $preferences) }
                }
            }
        } header: { Text(title) } footer: {
            if let note { SectionNote(note) }
        }
    }
}
