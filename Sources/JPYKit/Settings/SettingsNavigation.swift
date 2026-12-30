import SwiftUI

/// A change someone may want back. What changed again since then stays as it is now.
struct SettingsUndo {
    let message: String
    /// Only what the change touched, as it was and as it became.
    private let before, after: PreferenceFields
    private let removed: [(index: Int, setup: Setup)]
    /// Taking it back in another setup would change that one instead.
    private let setup: Setup.ID?

    init(_ message: String, from old: PreferenceValues, to new: PreferenceValues, touching paths: (String) -> Bool) {
        self.message = message
        let fields = new.fields
        before = old.fields.filter { paths($0.key) && !($0.value as AnyObject).isEqual(fields[$0.key]) }
        after = fields
        let kept = Set(new.setups.map(\.id))
        removed = old.setups.enumerated().filter { !kept.contains($0.element.id) }.map { ($0.offset, $0.element) }
        setup = new.activeSetup
    }

    /// nil when nothing is left to take back.
    func takenBack(from values: PreferenceValues) -> PreferenceValues? {
        guard setup == values.activeSetup, values.setups.count + removed.count <= Setup.limit else { return nil }
        let now = values.fields
        var result = values.setting(before.filter { $0.key != "setups" && (now[$0.key] as AnyObject).isEqual(after[$0.key]) })
        removed.forEach { result.putBack($0.setup, at: $0.index) }
        return result == values ? nil : result
    }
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
        undo = SettingsUndo(message, from: old, to: new, touching: paths)
        AccessibilityNotification.Announcement(message).post()
    }

    func canTakeBack(on preferences: Preferences) -> Bool { undo?.takenBack(from: preferences.values) != nil }

    func takeBack(on preferences: Preferences) {
        if let values = undo?.takenBack(from: preferences.values) { preferences.values = values }
        undo = nil
    }

    func dismissUndo() { undo = nil }
}

/// Stays until the next change, so there is no race to click it.
struct UndoBar: View {
    let navigation: SettingsNavigation
    let preferences: Preferences

    var body: some View {
        if let undo = navigation.undo, navigation.canTakeBack(on: preferences) {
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
