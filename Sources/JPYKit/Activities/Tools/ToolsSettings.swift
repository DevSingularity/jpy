import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct ToolsSettings: View {
    let model: ToolsModel
    @Bindable var preferences: Preferences

    private var options: ToolsOptions { preferences.values.toolsOptions }

    var body: some View {
        Section {
            ForEach(options.tools) { tool in row(tool) }
            ForEach(ToolsOptions.Tool.allCases.filter { !options.tools.contains($0) }) { tool in row(tool) }
        } footer: {
            SectionNote("Up to six. Half a page shows the first three.")
        }
        ShortcutPicker(shortcuts: model.shortcuts, options: $preferences.values.toolsOptions)
        MoreSettings {
            Section("Keep awake") {
                Picker("Usual length", selection: $preferences.values.toolsOptions.awakeSpan) {
                    ForEach(KeepAwake.Span.allCases, id: \.self) { Text($0.spoken).tag($0) }
                }
                Toggle("Keep the display on too", isOn: Binding { model.awake.keepsDisplayOn } set: { model.awake.setKeepsDisplayOn($0) })
            }
            Section {
                Picker(selection: $preferences.values.toolsOptions.batteryFloor) {
                    ForEach(ToolsOptions.batteryFloors, id: \.self) { Text($0 == 0 ? "Never" : "Below \($0)%").tag($0) }
                } label: {
                    Text("Stop on low battery")
                    Text("Only when not plugged in.")
                }
                Toggle(isOn: $preferences.values.toolsOptions.sleepsWhileLocked) {
                    Text("Pause while locked")
                    Text("Keep awake lets the Mac sleep while it is locked, and goes on when you are back.")
                }
                Picker("Copy colours as", selection: Binding { model.colors.saved.format } set: { model.colors.setFormat($0) }) {
                    ForEach(ColorFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
        }
    }

    private func row(_ tool: ToolsOptions.Tool) -> some View {
        let isShown = options.tools.contains(tool), title = options.title(tool)
        return HStack {
            Toggle(isOn: Binding { isShown } set: { preferences.values.toolsOptions.set(tool, shown: $0) }) {
                HStack(spacing: 6) {
                    Image(systemName: tool.symbol).frame(width: 20).accessibilityHidden(true)
                    Text(title).lineLimit(1)
                }
            }
            .toggleStyle(.checkbox)
            .disabled(options.tools == [tool] || !isShown && options.tools.count >= ToolsOptions.limit)
            Spacer()
            if isShown {
                Button("Move \(title) up", systemImage: "chevron.up") { preferences.values.toolsOptions.move(tool, by: -1) }
                    .labelStyle(.iconOnly)
                    .disabled(tool == options.tools.first)
                Button("Move \(title) down", systemImage: "chevron.down") { preferences.values.toolsOptions.move(tool, by: 1) }
                    .labelStyle(.iconOnly)
                    .disabled(tool == options.tools.last)
            }
        }
        .buttonStyle(.borderless)
    }
}
