import SwiftUI

struct ScriptSettings: View {
    let model: ScriptModel
    @Bindable var preferences: Preferences
    @State private var draft: ScriptCommand?

    var body: some View {
        Section {
            if !model.commands.isEmpty {
                Picker("Show command", selection: selectedID) {
                    ForEach(model.commands) { command in
                        Text(command.title).lineLimit(1).tag(Optional(command.id))
                    }
                }
                if let command = model.selection {
                    HStack {
                        Button("Edit command…") { draft = command }
                        Spacer()
                        Button("Delete command") {
                            if draft?.id == command.id { draft = nil }
                            model.remove(command.id)
                        }
                    }
                }
            }
            Menu("Add command") {
                Button("Blank command") { draft = ScriptCommand(name: "", command: "") }
                Divider()
                ForEach(Self.examples) { example in
                    Button(example.title) { draft = ScriptCommand(name: example.name, command: example.command) }
                }
            }
            if draft != nil {
                editor
            }
        } header: {
            Text("Commands")
        } footer: {
            SectionNote("Saved commands run using zsh with your account’s permissions. The first output line is the headline. Start it with a number from 0 to 100 for a gauge. Use label | value on later lines for rows.")
        }
        Section {
            Picker("Run every", selection: Binding {
                model.minutes
            } set: {
                preferences.values.scriptOptions.minutes = $0
            }) {
                ForEach(Set([1, 5, 15, 30, 60, model.minutes]).sorted(), id: \.self) { minutes in
                    Text(minutes == 1 ? "1 minute" : "\(minutes) minutes").tag(minutes)
                }
            }
            Toggle("Colour by exit status", isOn: $preferences.values.scriptOptions.colorsByExitStatus)
            Picker("Beside the camera", selection: $preferences.values.scriptOptions.closed) {
                ForEach(ScriptOptions.Closed.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("When clicked", selection: $preferences.values.scriptOptions.click) {
                ForEach(ScriptOptions.Click.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Output")
        } footer: {
            SectionNote("Commands run while the tile is visible and while closed if enabled. They skip your shell profile. Tools from Homebrew work by name, others you installed need their full path. Commands stop after 10 seconds and keep up to 16 KB of output.")
        }
    }

    private var selectedID: Binding<UUID?> {
        Binding { model.selection?.id } set: { preferences.values.scriptOptions.selectedID = $0 }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name", text: draftText(\.name))
            Text("Shell command")
            TextEditor(text: draftText(\.command))
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 64, maxHeight: 96)
                .accessibilityLabel("Shell command")
                .onExitCommand { draft = nil }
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

    private static let examples = [
        ScriptCommand(name: "Disk space", command: #"df -h / | awk 'NR == 2 { print $5 " used"; print "Available | " $4 }'"#),
        ScriptCommand(name: "Git status", command: #"""
            # Set folder to your local repository.
            folder="$HOME"
            git --no-optional-locks -c core.fsmonitor=false -C "$folder" status --short --branch
            """#),
        ScriptCommand(name: "Battery health", command: #"pmset -g batt; system_profiler SPPowerDataType | grep -E 'Cycle Count:|Condition:|Maximum Capacity:'"#),
    ]
}
