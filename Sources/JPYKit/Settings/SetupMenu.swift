import AppKit

/// Your setups in the menu bar item. Built when it opens, because names change.
@MainActor
final class SetupMenu: NSMenu, NSMenuDelegate {
    private let preferences: Preferences
    private let manage: () -> Void

    init(preferences: Preferences, manage: @escaping () -> Void) {
        (self.preferences, self.manage) = (preferences, manage)
        super.init(title: "Setups")
        delegate = self
    }

    required init(coder: NSCoder) { fatalError("Not used") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        removeAllItems()
        for setup in preferences.values.setups {
            let item = addItem(withTitle: setup.name, action: #selector(use), keyEquivalent: "")
            item.target = self
            item.representedObject = setup.id
            item.state = setup.id == preferences.values.activeSetup ? .on : .off
        }
        if !items.isEmpty { addItem(.separator()) }
        addItem(withTitle: "Manage Setups…", action: #selector(openSetups), keyEquivalent: "").target = self
    }

    @objc private func use(_ item: NSMenuItem) {
        guard let id = item.representedObject as? Setup.ID else { return }
        preferences.values.switchTo(id)
    }

    @objc private func openSetups() { manage() }
}
