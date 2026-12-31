import AppKit
import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct CaptureSettings: View {
    let model: CaptureModel
    @Bindable var preferences: Preferences
    @State private var confirmsDelete = false

    private var options: Binding<CaptureOptions> { $preferences.values.captureOptions }

    var body: some View {
        Section {
            ForEach(CaptureAction.allCases) { action in
                Toggle(isOn: Binding { options.wrappedValue.actions.contains(action) } set: { options.wrappedValue.set(action, shown: $0) }) {
                    Label(action.title, systemImage: action.symbol)
                }
                .disabled(options.wrappedValue.actions == [action])
            }
        } header: { Text("On the tile") } footer: { SectionNote("Search and shortcuts still reach the ones you turn off.") }

        Section("Text") {
            Toggle(isOn: options.joinsLines) {
                Text("Join wrapped lines")
                Text("Turns lines that were only broken to fit back into paragraphs. Lists and code keep their lines.")
            }
        }
        pictures
        Section {
            Toggle("Play the camera sound", isOn: options.hasSound)
        } header: { Text("Sound") }
        shortcuts
    }

    private var pictures: some View {
        Section {
            Picker("Put them in", selection: options.destination) {
                ForEach(CaptureOptions.Destination.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if options.wrappedValue.destination == .folder {
                LabeledContent("Folder") {
                    HStack {
                        Text(options.wrappedValue.folderURL.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Button("Choose…", action: chooseFolder)
                    }
                }
            }
            Picker("Format", selection: options.format) {
                Text("PNG").tag(CaptureOptions.Format.png)
                Text("JPEG, smaller files").tag(CaptureOptions.Format.jpeg)
            }
            Picker("Wait first", selection: options.delay) {
                ForEach(CaptureOptions.delays, id: \.self) { Text($0 == 0 ? "No" : "\($0) seconds").tag($0) }
            }
            Toggle(isOn: options.includesPointer) {
                Text("Include the pointer")
                Text("Only in pictures of the whole screen.")
            }
            ConfirmingPicker(title: "Keep on the tile", options: CaptureOptions.keepChoices.map { ($0, $0 == 0 ? "None" : "Last \($0)") }, selection: options.kept,
                             removals: model.excess, noun: ("older picture", "older pictures"), verb: "Delete")
                .onChange(of: options.wrappedValue.kept) { model.prune() }
            if !model.stored.isEmpty {
                Button("Delete kept pictures", role: .destructive) { confirmsDelete = true }
                    .confirmationDialog("Delete the \(model.stored.count == 1 ? "picture" : "\(model.stored.count) pictures") kept by Capture?", isPresented: $confirmsDelete) {
                        Button("Delete", role: .destructive, action: model.removeAll)
                    } message: { Text("Pictures on the shelf or in your folder stay.") }
            }
        } header: { Text("Pictures") } footer: { SectionNote("Kept pictures are not encrypted, and Time Machine leaves them out. Text you grab is never kept as a picture. Everything is read on this Mac.") }
    }

    private var shortcuts: some View {
        Section {
            // The first section lists the same actions. With equal ids, macOS puts rows in the wrong card.
            ForEach(CaptureAction.allCases, id: \.title) { action in
                ShortcutRecorder(title: action.title, key: options.shortcuts[action], others: preferences.values.namedShortcuts(except: .capture(action)),
                                 isUnavailable: model.unavailableShortcuts.contains(action), pause: model.pauseShortcuts)
            }
        } header: { Text("Shortcuts") } footer: { SectionNote(preferences.values.inUse.contains(.capture) ? "They work in any app." : "They work once Capture is on a page or in the header.") }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = options.wrappedValue.folderURL
        panel.prompt = "Choose"
        panel.begin { response in
            guard response == .OK, let path = panel.url?.path else { return }
            MainActor.assumeIsolated { options.wrappedValue.folder = path }
        }
    }
}
