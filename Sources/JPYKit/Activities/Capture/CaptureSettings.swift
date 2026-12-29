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
                Toggle(isOn: Binding { !options.wrappedValue.hidden.contains(action) } set: { options.wrappedValue.set(action, shown: $0) }) {
                    Label(action.title, systemImage: action.symbol)
                }
                .disabled(options.wrappedValue.shown == [action])
            }
            SectionNote("Search and shortcuts still reach the ones you turn off.")
        } header: { Text("On the tile") }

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
                        Button("Choose", action: chooseFolder)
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
            Picker("Keep on the tile", selection: options.kept) {
                ForEach(CaptureOptions.keepChoices, id: \.self) { Text($0 == 0 ? "None" : "Last \($0)").tag($0) }
            }
            if !model.stored.isEmpty {
                Button("Delete kept pictures", role: .destructive) { confirmsDelete = true }
                    .confirmationDialog("Delete the \(model.stored.count) pictures kept by Capture?", isPresented: $confirmsDelete) {
                        Button("Delete", role: .destructive, action: model.removeAll)
                    } message: { Text("Pictures on the shelf or in your folder stay.") }
            }
        } header: { Text("Pictures") } footer: { SectionNote("Text you grab is never kept as a picture. Everything is read on this Mac.") }
    }

    private var shortcuts: some View {
        Section {
            ForEach(CaptureAction.allCases) { action in
                ShortcutRecorder(title: action.title, key: options.shortcuts[action], others: others(except: action),
                                 isUnavailable: model.unavailableShortcuts.contains(action), pause: model.pauseShortcuts)
            }
            SectionNote("They work in any app while Capture is on a page or in the header.")
        } header: { Text("Shortcuts") }
    }

    private func others(except action: CaptureAction) -> [(name: String, key: HotKey)] {
        let search = preferences.values.quickShortcut.map { [("Search", $0)] } ?? []
        let own = CaptureAction.allCases.filter { $0 != action }.compactMap { other in options.wrappedValue.shortcuts[other].map { (other.title, $0) } }
        return search + preferences.values.namedShortcuts(except: .quick) + own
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
