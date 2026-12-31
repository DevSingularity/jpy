import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Sections for the settings window. Lives inside a grouped Form.
struct ClipboardSettings: View {
    let model: ClipboardModel
    @Bindable var preferences: Preferences
    @State private var asksToClear = false

    var body: some View {
        Section {
            Toggle(isOn: $preferences.values.clipboardOptions.keepsHistory) {
                Text("Keep a history")
                if !preferences.values.clipboardOptions.keepsHistory { Text("What you have stays until you clear it.") }
            }
            if model.isBlocked {
                LabeledContent {
                    Link("Open System Settings", destination: ClipboardAccess.settings)
                } label: {
                    Label("macOS blocks clipboard access", systemImage: "lock.fill")
                    Text("Allow jpy under Paste from Other Apps.")
                }
            }
        } footer: {
            if preferences.values.running.contains(.clipboard) {
                SectionNote("Set its shortcuts under Shortcuts.")
            } else {
                SectionNote("Starts once Clipboard is on a page or has a shortcut under Shortcuts.")
            }
        }
        pasting
        if model.writer != nil { rewriting }
        keeping
        Section {
            ForEach(preferences.values.clipboardIgnoredApps, id: \.self) { bundleID in
                IgnoredAppRow(app: InstalledApp(bundleID: bundleID)) {
                    preferences.values.clipboardIgnoredApps.removeAll { $0 == bundleID }
                }
            }
            addMenu
        } header: { Text("Ignored apps") } footer: {
            SectionNote("Copies from these apps are not kept. Passwords an app marks as private are never kept.")
        }
        MoreSettings {
            look
            Section {} footer: {
                SectionNote("Never sent or backed up. Not encrypted, but only your account can open the folder.")
            }
        }
    }

    private var look: some View {
        Group {
            Section {
                Picker("On the tile", selection: $preferences.values.clipboardOptions.tile) {
                    Text("Recent copies").tag(ClipboardOptions.Shows.recent)
                    Text("Pinned copies").tag(ClipboardOptions.Shows.pinned)
                }
                Picker("Rows", selection: $preferences.values.clipboardOptions.rows) {
                    Text("Comfortable").tag(ClipboardOptions.Rows.comfortable)
                    Text("Compact").tag(ClipboardOptions.Rows.compact)
                }
                Toggle(isOn: $preferences.values.clipboardOptions.movesUsed) {
                    Text("Move used copies to the top")
                    Text("Otherwise they keep the order you copied.")
                }
                Toggle(isOn: $preferences.values.clipboardOptions.pastesPlain) {
                    Text("Paste without formatting")
                    Text("Shift does the opposite.")
                }
                Toggle("Play a sound when something is copied", isOn: $preferences.values.clipboardOptions.playsSound)
                    .disabled(!preferences.values.clipboardOptions.keepsHistory)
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
                SectionNote("Right-click a pinned copy, or press Command G in the history. Removing a group keeps its copies pinned.")
            }
        }
    }

    private var pasting: some View {
        Section {
            Picker(selection: $preferences.values.pastesDirectly) {
                Text("Pastes into the app in front").tag(true)
                Text("Copies, and you paste").tag(false)
            } label: {
                Text("Return key")
                Text("Command Return does the other one.")
            }
            if preferences.values.pastesDirectly || preferences.values.clipboardOptions.pasteNextShortcut != nil {
                LabeledContent {
                    if !model.canPaste { Button("Allow", action: model.turnOnPasting) }
                } label: {
                    Label {
                        Text(model.canPaste ? allowed : AccessMemory.shared.isForgotten ? AccessMemory.explanation
                             : model.isAwaitingAccess ? AppAccess.system.howTo : "Pasting needs \(AppAccess.system.name)")
                        if !model.canPaste { Text("Until then jpy copies, and Command V pastes.") }
                    } icon: {
                        Image(systemName: model.canPaste ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(model.canPaste ? .green : .orange)
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.accessChanged() }
    }

    /// Apple Intelligence has its switch on the page of Siri.
    private static let intelligence = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!

    private var rewriting: some View {
        Section {
            LabeledContent {
                if model.writerState == .off { Link("Open System Settings", destination: Self.intelligence) }
            } label: {
                Text("Rewrite copies")
                Text(rewritingState)
            }
        }
        .task { await model.refreshWriter() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await model.refreshWriter() } }
    }

    private var rewritingState: String {
        switch model.writerState {
        case .ready: "Command J on a copy can fix its spelling, shorten it or change its tone. Apple's model does it on this Mac."
        case .off: "Turn on Apple Intelligence to fix the spelling of a copy, shorten it or change its tone with Command J."
        case .preparing: "Apple's model is not ready yet. macOS is still loading it."
        case .impossible: "This Mac cannot use Apple's model."
        case nil: "Loading"
        }
    }

    private var limit: Int { preferences.values.clipboardOptions.limit }

    private var keeping: some View {
        Section {
            ConfirmingPicker(title: "Keep copies for",
                             options: [(7, "1 week"), (30, "1 month"), (90, "3 months"), (365, "1 year"), (0, "Forever")],
                             selection: $preferences.values.clipboardDays,
                             removals: { model.expired(days: $0, limit: limit).count }, noun: ("older copy", "older copies"), verb: "Delete")
                .onChange(of: preferences.values.clipboardDays) { model.prune() }
            ConfirmingPicker(title: "Keep at most",
                             options: [(100, "100 copies"), (500, "500 copies"), (1000, "1,000 copies"), (5000, "5,000 copies"), (0, "No limit")],
                             selection: $preferences.values.clipboardOptions.limit,
                             removals: { model.expired(days: preferences.values.clipboardDays, limit: $0).count }, noun: ("older copy", "older copies"), verb: "Delete")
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
            if model.keptPictures > 0 {
                LabeledContent {
                    Button("Show in Finder", action: model.showKeptPictures)
                    Button("OK", action: model.noteKeptPictures)
                } label: {
                    Text(model.keptPictures == 1 ? "1 picture kept" : "\(model.keptPictures.formatted()) pictures kept")
                    Text("The file with your history was missing. Its pictures are in a folder beside it.")
                }
            }
        } footer: {
            SectionNote("Pinned copies always stay and never count.")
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

    private var allowed: String {
        let access = AppAccess.system
        return access.reach == .chosenApps ? "Pastes into the apps you chose in \(access.name). In others jpy copies." : "\(access.name) is allowed"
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
