import AppKit
import SwiftUI

/// The top of General: does everything work, and if not, what to click.
struct StatusSettings: View {
    let status: JPYStatus
    let services: Services
    let open: (SettingsSection) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            summary
            ForEach(status.items, content: row)
        }
        .onChange(of: services.preferences.values) { status.refresh() }
        .onChange(of: services.quick.unavailableShortcuts) { status.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in status.refresh() }
        .task { await status.follow() }
        if !status.optional.isEmpty { Section("Optional") { ForEach(status.optional, content: row) } }
    }

    private func row(_ item: Attention) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(item)).font(.title3).foregroundStyle(.secondary).frame(width: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title(item))
                Text(reason(item)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            action(item)
        }
    }

    private var summary: some View {
        let count = status.items.count, isWhole = status.optional.isEmpty
        return HStack(spacing: 12) {
            AppIcon().scaleEffect(0.043).frame(width: 44, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(count == 0 ? isWhole ? "Everything works" : "Nothing needs you" : count == 1 ? "1 thing needs you" : "\(count) things need you").font(.title3.weight(.semibold))
                Text(count == 0 ? isWhole ? "Nothing is waiting for you." : "What you have not allowed is below." : "Until then, the rest of jpy works.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: count == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title2).foregroundStyle(count == 0 ? .green : .orange).accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ item: Attention) -> String {
        switch item {
        case .permission(let permission, _): permission.symbol
        case .forgotten: WelcomePermission.accessibility.symbol
        case .copiesBlocked: "doc.on.clipboard.fill"
        case .shortcutsTaken: "keyboard.fill"
        case .refused: SettingsSection.connections.symbol
        case .loginBlocked: "power"
        }
    }

    private func title(_ item: Attention) -> String {
        switch item {
        case .permission(let permission, _): permission.title
        case .forgotten: WelcomePermission.accessibility.title
        case .copiesBlocked: "Paste from Other Apps"
        case .shortcutsTaken(let count): count == 1 ? "1 shortcut is taken" : "\(count) shortcuts are taken"
        case .refused(let service): service.title
        case .loginBlocked: "Open at login"
        }
    }

    private func reason(_ item: Attention) -> String {
        switch item {
        case .permission(let permission, let status): permission.reason(for: services.preferences.values, status: status)
        case .forgotten: AccessMemory.explanation
        case .copiesBlocked: "Keeps what you copy. Without it, the clipboard history stays empty."
        case .shortcutsTaken: "Another app has the same keys, so jpy does not get them."
        case .refused(.github) where services.connections.usesGitHubCLI: "jpy could not use your GitHub CLI login. Run gh auth login in Terminal, and your pull requests come back."
        case .refused(let service): "\(service.title) does not accept your token any more. Replace it, and your things come back."
        case .loginBlocked: "macOS does not open jpy yet. Turn on jpy under Login Items."
        }
    }

    @ViewBuilder
    private func action(_ item: Attention) -> some View {
        switch item {
        case .permission(let permission, .notAsked):
            Button("Allow") { Task { await status.ask(for: permission) } }.disabled(status.isAsking).accessibilityLabel("Allow \(permission.title)")
        case .permission(let permission, _): systemSettings(permission.settingsPage, for: permission.title)
        case .forgotten: systemSettings(AccessMemory.settingsPage, for: WelcomePermission.accessibility.title)
        case .copiesBlocked: systemSettings(ClipboardAccess.settings, for: "Paste from Other Apps")
        case .shortcutsTaken: Button("Change") { open(.shortcuts) }.accessibilityLabel("Change shortcuts")
        case .refused(let service): Button("Open Connections") { open(.connections) }.accessibilityLabel("Open Connections for \(service.title)")
        case .loginBlocked: Button("Open System Settings", action: LoginItem.openSystemSettings).accessibilityLabel("Open System Settings for Login Items")
        }
    }

    private func systemSettings(_ page: URL, for title: String) -> some View {
        Button("Open System Settings") { openURL(page) }.accessibilityLabel("Open System Settings for \(title)")
    }
}
