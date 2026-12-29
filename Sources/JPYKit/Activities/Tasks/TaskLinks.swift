import AppKit

@MainActor
enum TaskLinks {
    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") { NSWorkspace.shared.open(url) }
    }

    /// The app when it is installed, the website otherwise.
    static func open(_ item: TaskItem) {
        let workspace = NSWorkspace.shared
        if let link = item.links.first(where: { workspace.urlForApplication(toOpen: $0) != nil }), workspace.open(link) { return }
        if item.source == .reminders { workspace.open(URL(fileURLWithPath: "/System/Applications/Reminders.app")) }
    }
}
