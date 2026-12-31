import AppKit
import SwiftUI

struct ScriptSettings: View {
    let model: ScriptModel
    @Bindable var preferences: Preferences
    @State private var draft: ScriptCommand?

    var body: some View {
        Section {
            if model.commands.count > 1 {
                Picker("Show command", selection: selectedID) {
                    ForEach(model.commands) { command in
                        Text(command.title).lineLimit(1).tag(Optional(command.id))
                    }
                }
            }
            ForEach(model.commands) { command in
                row(command)
                if draft?.id == command.id { editor }
            }
            Menu("Add command") {
                Button("Blank command") { draft = ScriptCommand(name: "", command: "") }
                Divider()
                ForEach(ScriptCommand.examples) { example in
                    Button(example.title) { draft = ScriptCommand(name: example.name, command: example.command) }
                }
            }
            if let draft, !model.commands.contains(where: { $0.id == draft.id }) { editor }
        } header: {
            Text("Commands")
        } footer: {
            SectionNote("Half a page shows the chosen command, a whole page up to four. Commands run in zsh with your account’s permissions, and only you can add them. The first line they print is large. A number from 0 to 100 at its start gives a gauge, and `label | value` on later lines gives rows. A [card](https://github.com/DevSingularity/jpy/blob/main/docs/COMPONENTS.md#cards) can show more, and [scripts for xbar and SwiftBar](https://github.com/DevSingularity/jpy/blob/main/docs/COMPONENTS.md#scripts-for-xbar-and-swiftbar) work too.")
        }
        Section {
            Picker("Run every", selection: Binding { model.minutes } set: { preferences.values.scriptOptions.minutes = $0 }) {
                ForEach(intervals(with: model.minutes), id: \.self) { Text(Self.name(of: $0)).tag($0) }
            }
            Toggle("Colour by exit status", isOn: $preferences.values.scriptOptions.colorsByExitStatus)
            Picker("What shows while closed", selection: $preferences.values.scriptOptions.closed) {
                ForEach(ScriptOptions.Closed.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("When clicked", selection: $preferences.values.scriptOptions.click) {
                ForEach(ScriptOptions.Click.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Output")
        } footer: {
            SectionNote("Commands run while you see them, and while closed if you switch that on. A card that needs you then comes first. They skip your shell profile. Tools from Homebrew work by name, others you installed need their full path. Commands stop after 10 seconds and keep up to 16 KB of output.")
        }
        ProgressSettings(model: model, preferences: preferences)
    }

    private var selectedID: Binding<UUID?> {
        Binding { model.selection?.id } set: { preferences.values.scriptOptions.selectedID = $0 }
    }

    private func intervals(with own: Int) -> [Int] { Set([1, 5, 15, 30, 60, own]).sorted() }

    private static func name(of minutes: Int) -> String { minutes == 1 ? "1 minute" : "\(minutes) minutes" }

    private func row(_ command: ScriptCommand) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(command.title).lineLimit(1)
                if command.minutes != nil { Text("Every \(Self.name(of: model.minutes(of: command)))").font(.callout).foregroundStyle(.secondary) }
            }
            Spacer()
            Button("Edit \(command.title)", systemImage: "pencil") { draft = draft?.id == command.id ? nil : command }.help("Edit")
            OrderButtons(item: command, title: command.title, list: Binding { model.commands } set: { model.reorder($0) })
            Button("Delete \(command.title)", systemImage: "trash") {
                if draft?.id == command.id { draft = nil }
                model.remove(command.id)
            }
            .help("Delete")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: draftText(\.name))
            Text("Shell command")
            TextEditor(text: draftText(\.command))
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 64, maxHeight: 160)
                .accessibilityLabel("Shell command")
                .onExitCommand { draft = nil }
            Picker("Run this one every", selection: Binding { draft?.minutes } set: { draft?.minutes = $0 }) {
                Text("As often as the others").tag(Int?.none)
                ForEach(intervals(with: draft?.minutes ?? 5), id: \.self) { Text(Self.name(of: $0)).tag(Optional($0)) }
            }
            HStack {
                Button("Cancel") { draft = nil }
                Spacer()
                Button("Save command") {
                    if var command = draft {
                        command.name = command.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        model.save(command)
                        draft = nil
                    }
                }
                .disabled(draft?.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false)
            }
        }
    }

    private func draftText(_ path: WritableKeyPath<ScriptCommand, String>) -> Binding<String> {
        Binding { draft?[keyPath: path] ?? "" } set: { draft?[keyPath: path] = $0 }
    }
}

private struct ProgressSettings: View {
    let model: ScriptModel
    let preferences: Preferences
    @State private var isCopied = false
    @State private var hasFailed = false

    private var folder: URL { model.progress.folder }

    var body: some View {
        Section {
            Toggle("Show progress of other programs", isOn: Binding { model.options.showsProgress } set: { hasFailed = !model.setShowsProgress($0) })
            if hasFailed { Caution("Could not make the folder for it.", isError: true) }
            if model.options.showsProgress {
                LabeledContent {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                } label: {
                    Text("Folder")
                    Text((folder.path as NSString).abbreviatingWithTildeInPath).textSelection(.enabled)
                }
                LabeledContent {
                    Button(isCopied ? "Copied" : "Copy function") {
                        isCopied = Clipboard.write { $0.setString(ProgressFiles.shellFunction, forType: .string) }
                    }
                } label: {
                    Text("For Terminal")
                    Text("Put it in ~/.zshrc and open a new window. Then `jpylive make` shows how make is doing.")
                }
                DisclosureGroup("What it does") {
                    Text(verbatim: ProgressFiles.shellFunction)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        } header: {
            Text("Progress")
        } footer: {
            SectionNote(model.options.showsProgress && !preferences.values.showsWhileClosed(.script)
                ? "Switch on While closed at the top to see progress beside the camera."
                : "A build, an export or a backup can save how far it is as a small file in jpy’s folder. jpy only shows it. It never runs anything from there.")
        }
    }
}
