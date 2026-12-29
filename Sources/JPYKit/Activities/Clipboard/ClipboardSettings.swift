import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sections for the settings window. Lives inside a grouped Form.
struct ClipboardSettings: View {
    let model: ClipboardModel
    @Bindable var preferences: Preferences
    @State private var canPaste = Paster.canPaste
    @State private var asksToClear = false

    private static let shortcut = PreferenceValues().clipboardShortcut

    init(model: ClipboardModel, preferences: Preferences) {
        self.model = model
        self.preferences = preferences
    }

    var body: some View {
        Section {
            Toggle(isOn: isOn) {
                Text("Open with a shortcut")
                if preferences.values.clipboardShortcut == Self.shortcut { Text("Shift Command V") }
            }
            if model.isBlocked {
                LabeledContent {
                    Link("Open settings", destination: ClipboardAccess.settings)
                } label: {
                    Label("macOS blocks clipboard access", systemImage: "lock.fill")
                    Text("Under Paste from Other Apps, set jpy to Allow.")
                }
            }
        } header: { Text("Clipboard history") } footer: {
            SectionNote(preferences.values.inUse.contains(.clipboard)
                ? "Clipboard is on a page or in the header, so history is kept even without the shortcut."
                : "Without the shortcut, jpy keeps no history.")
        }
        pasting
        keeping
        Section {
            ForEach(preferences.values.clipboardIgnoredApps, id: \.self) { bundleID in
                IgnoredAppRow(app: InstalledApp(bundleID: bundleID)) {
                    preferences.values.clipboardIgnoredApps.removeAll { $0 == bundleID }
                }
            }
            addMenu
        } header: { Text("Ignored apps") } footer: {
            SectionNote("Nothing copied in these apps is kept. Passwords that apps mark as private are always skipped.")
        }
        Section("Privacy") {
            Text("Your history stays on this Mac, in a folder only your account can open. jpy does not encrypt it, leaves it out of backups and never sends it anywhere.")
                .foregroundStyle(.secondary)
        }
    }

    private var isOn: Binding<Bool> {
        Binding { preferences.values.clipboardShortcut != nil } set: { preferences.values.clipboardShortcut = $0 ? Self.shortcut : nil }
    }

    private var pasting: some View {
        Section {
            Toggle(isOn: $preferences.values.pastesDirectly) {
                Text("Paste into the app in front")
                Text("Otherwise jpy copies, and you paste.")
            }
            if preferences.values.pastesDirectly {
                LabeledContent {
                    if !canPaste { Button("Allow") { requestAccessibility() } }
                } label: {
                    Label {
                        Text(canPaste ? "Accessibility is allowed" : "Needs Accessibility to press the keys for you")
                    } icon: {
                        Image(systemName: canPaste ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(canPaste ? .green : .orange)
                    }
                }
            }
        } header: { Text("Pasting") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in canPaste = Paster.canPaste }
    }

    private var keeping: some View {
        Section {
            Picker("Keep copies", selection: $preferences.values.clipboardDays) {
                ForEach([(7, "1 week"), (30, "1 month"), (90, "3 months"), (365, "1 year"), (0, "Forever")], id: \.0) { Text($0.1).tag($0.0) }
            }
            .onChange(of: preferences.values.clipboardDays) { model.prune() }
            LabeledContent {
                Button("Clear history…", role: .destructive) { asksToClear = true }.disabled(model.items.isEmpty)
            } label: {
                Text("\(model.items.count.formatted()) \(model.items.count == 1 ? "copy" : "copies")")
                Text(model.items.reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file)))
            }
            .confirmationDialog("Clear the clipboard history?", isPresented: $asksToClear) {
                if model.items.contains(where: \.isPinned) {
                    Button("Clear all but pinned", role: .destructive) { model.clear(keepsPinned: true) }
                }
                Button("Clear everything", role: .destructive) { model.clear(keepsPinned: false) }
            } message: { Text("You cannot undo this.") }
        } header: { Text("History") } footer: {
            SectionNote("Pinned copies always stay. A shorter time removes older copies right away.")
        }
    }

    private var addMenu: some View {
        Menu("Add app") {
            ForEach(runningApps) { app in
                Button { ignore(app.bundleID) } label: { Label { Text(app.name) } icon: { Image(nsImage: app.icon) } }
            }
            Divider()
            Button("Choose another app…") { chooseApp() }
        }
        .fixedSize()
    }

    private var runningApps: [InstalledApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier)
            .filter { !preferences.values.clipboardIgnoredApps.contains($0) && $0 != Bundle.main.bundleIdentifier }
            .map(InstalledApp.init)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func ignore(_ bundleID: String) {
        guard !preferences.values.clipboardIgnoredApps.contains(bundleID) else { return }
        preferences.values.clipboardIgnoredApps.append(bundleID)
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Ignore"
        panel.begin { response in
            guard response == .OK, let id = panel.url.flatMap({ Bundle(url: $0)?.bundleIdentifier }) else { return }
            MainActor.assumeIsolated { ignore(id) }
        }
    }

    private func requestAccessibility() {
        // Shows the system prompt, which leads to the right settings pane.
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    }
}

private struct InstalledApp: Identifiable {
    let bundleID: String
    let name: String
    let icon: NSImage
    let isInstalled: Bool
    var id: String { bundleID }
    /// Names for the apps on the default list, which may not be installed.
    private static let defaultNames = ["com.1password.1password": "1Password", "com.bitwarden.desktop": "Bitwarden"]

    init(bundleID: String) {
        self.bundleID = bundleID
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        isInstalled = url != nil
        name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? Self.defaultNames[bundleID] ?? bundleID
        icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle)
    }
}

private struct IgnoredAppRow: View {
    let app: InstalledApp
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: app.icon).resizable().frame(width: 22, height: 22).opacity(app.isInstalled ? 1 : 0.5)
            Text(app.name)
            if !app.isInstalled { Text("Not installed").foregroundStyle(.secondary) }
            Spacer()
            Button("Stop ignoring \(app.name)", systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}
