import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sections for the settings window. Lives inside a grouped Form.
struct ClipboardSettings: View {
    let model: ClipboardModel
    @Bindable var preferences: Preferences
    @State private var canPaste = Paster.canPaste
    @State private var asksToClear = false

    init(model: ClipboardModel, preferences: Preferences) {
        self.model = model
        self.preferences = preferences
    }

    var body: some View {
        Section {
            Toggle(isOn: $preferences.values.clipboardOptions.keepsHistory) {
                Text("Keep a history")
                if !preferences.values.clipboardOptions.keepsHistory { Text("What you have stays until you clear it.") }
            }
            if model.isBlocked {
                LabeledContent {
                    Link("Open settings", destination: ClipboardAccess.settings)
                } label: {
                    Label("macOS blocks clipboard access", systemImage: "lock.fill")
                    Text("Allow jpy under Paste from Other Apps in privacy settings.")
                }
            }
            Toggle("Play a sound when something is copied", isOn: $preferences.values.clipboardOptions.playsSound)
                .disabled(!preferences.values.clipboardOptions.keepsHistory)
        } header: { Text("Clipboard history") } footer: {
            if preferences.values.running.contains(.clipboard) {
                SectionNote("Under Search you can change the shortcut that opens it, and record one that pastes your copies one after another.")
            } else {
                SectionNote("Copies are kept once Clipboard is on a page or has a shortcut under Search.")
            }
        }
        look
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

    private var look: some View {
        Group {
            Section("Look") {
                Picker("On the tile", selection: $preferences.values.clipboardOptions.tile) {
                    Text("Recent copies").tag(ClipboardOptions.Shows.recent)
                    Text("Pinned copies").tag(ClipboardOptions.Shows.pinned)
                }
                Picker("Rows", selection: $preferences.values.clipboardOptions.rows) {
                    Text("Comfortable").tag(ClipboardOptions.Rows.comfortable)
                    Text("Compact").tag(ClipboardOptions.Rows.compact)
                }
            }
            Section {
                ForEach($preferences.values.clipboardOptions.groups) { $group in
                    HStack {
                        TextField("Name", text: $group.name, prompt: Text("Name")).labelsHidden()
                        Button("Remove \(group.title)", systemImage: "minus.circle") {
                            preferences.values.clipboardOptions.groups.removeAll { $0.id == group.id }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
                Button("Add group") { preferences.values.clipboardOptions.groups.append(ClipboardGroup(name: "")) }
            } header: { Text("Pinned groups") } footer: {
                SectionNote("Sort pinned copies under names such as Work or Replies. Right-click a copy, or press Command G in the history. Removing a group keeps its copies pinned.")
            }
        }
    }

    private var pasting: some View {
        Section {
            Picker(selection: $preferences.values.pastesDirectly) {
                Text("Pastes into the app in front").tag(true)
                Text("Copies, and you paste").tag(false)
            } label: {
                Text("Return")
                Text("Command Return does the other one.")
            }
            Toggle(isOn: $preferences.values.clipboardOptions.movesUsed) {
                Text("Move used copies to the top")
                Text("Otherwise the history stays in the order you copied.")
            }
            Toggle(isOn: $preferences.values.clipboardOptions.pastesPlain) {
                Text("Paste without styling")
                Text("Hold Shift to do the opposite.")
            }
            if preferences.values.pastesDirectly || preferences.values.clipboardOptions.pasteNextShortcut != nil {
                LabeledContent {
                    if !canPaste { Button("Allow") { requestAccessibility() } }
                } label: {
                    Label {
                        Text(canPaste ? "Accessibility is allowed" : AccessMemory.shared.isForgotten ? AccessMemory.explanation : "Needs Accessibility to press the keys for you")
                    } icon: {
                        Image(systemName: canPaste ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(canPaste ? .green : .orange)
                    }
                }
            }
        } header: { Text("Pasting") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in canPaste = Paster.canPaste }
    }

    private var limit: Int { preferences.values.clipboardOptions.limit }

    private var keeping: some View {
        Section {
            ConfirmingPicker(title: "Keep copies for",
                             options: [(7, "1 week"), (30, "1 month"), (90, "3 months"), (365, "1 year"), (0, "Any time")],
                             selection: $preferences.values.clipboardDays,
                             removals: { model.expired(days: $0, limit: limit).count }, noun: ("older copy", "older copies"))
                .onChange(of: preferences.values.clipboardDays) { model.prune() }
            ConfirmingPicker(title: "Keep at most",
                             options: [(100, "100 copies"), (500, "500 copies"), (1000, "1,000 copies"), (5000, "5,000 copies"), (0, "No limit")],
                             selection: $preferences.values.clipboardOptions.limit,
                             removals: { model.expired(days: preferences.values.clipboardDays, limit: $0).count }, noun: ("older copy", "older copies"))
                .onChange(of: limit) { model.prune() }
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
        } header: { Text("Keeping") } footer: {
            SectionNote("Pinned copies always stay, and do not count towards the limit.")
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
            Image(nsImage: app.icon).resizable().frame(width: 22, height: 22).opacity(app.isInstalled ? 1 : 0.5).accessibilityHidden(true)
            Text(app.name)
            if !app.isInstalled { Text("Not installed").foregroundStyle(.secondary) }
            Spacer()
            Button("Stop ignoring \(app.name)", systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}
