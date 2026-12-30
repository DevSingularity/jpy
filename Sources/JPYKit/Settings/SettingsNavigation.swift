import SwiftUI

/// A change someone may want back. It touches only what that change touched.
struct SettingsUndo {
    let message: String
    fileprivate let before: PreferenceFields
    /// Taking it back in another setup would change that one instead.
    let setup: Setup.ID?
}

@MainActor @Observable
final class SettingsNavigation {
    var section = SettingsSection.general { didSet { if section != oldValue { showsMore = false } } }
    var showsMore = false
    /// The row a search led to, until it is found on the page.
    var row: SettingsHit?
    private(set) var undo: SettingsUndo?

    func open(_ hit: SettingsHit) {
        section = hit.section
        row = hit.row == nil ? nil : hit
        // The row may be in there.
        if row != nil { showsMore = true }
    }

    /// Runs a change, says what happened and offers to take it back. `paths` are the preferences it can touch.
    func perform(_ message: String, on preferences: Preferences, touching paths: (String) -> Bool, _ change: (inout PreferenceValues) -> Void) {
        let old = preferences.values
        var new = old
        change(&new)
        guard new != old else { return }
        preferences.values = new
        undo = SettingsUndo(message: message, before: old.fields.filter { paths($0.key) }, setup: new.activeSetup)
        AccessibilityNotification.Announcement(message).post()
    }

    func takeBack(on preferences: Preferences) {
        guard let undo else { return }
        preferences.values = preferences.values.setting(undo.before)
        self.undo = nil
    }

    func dismissUndo() { undo = nil }
}

/// Stays until the next change, so there is no race to click it.
struct UndoBar: View {
    let navigation: SettingsNavigation
    let preferences: Preferences

    var body: some View {
        if let undo = navigation.undo, undo.setup == preferences.values.activeSetup {
            HStack(spacing: 12) {
                Text(undo.message).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Undo") { navigation.takeBack(on: preferences) }
                Button("Dismiss", systemImage: "xmark") { navigation.dismissUndo() }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.background)
            .overlay(alignment: .top) { Divider() }
        }
    }
}
