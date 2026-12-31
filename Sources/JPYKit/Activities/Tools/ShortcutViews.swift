import SwiftUI

struct ShortcutTile: View {
    let shortcut: AppleShortcut
    let model: ToolsModel

    var body: some View {
        ToolTile(symbol: AppleShortcut.symbol, title: "Shortcut", isOn: model.shortcuts.isRunning(shortcut)) {
            Text(shortcut.name).font(.islandTitle).lineLimit(2)
        } controls: {
            Text(model.shortcuts.detail(shortcut) ?? "From the Shortcuts app").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2).padding(.bottom, 8)
            ShortcutButton(shortcut: shortcut, model: model, isWide: true)
        }
    }
}

struct ShortcutRow: View {
    let shortcut: AppleShortcut
    let model: ToolsModel

    var body: some View {
        ToolRow(symbol: AppleShortcut.symbol, title: shortcut.name, detail: model.shortcuts.detail(shortcut) ?? "Shortcut", isOn: model.shortcuts.isRunning(shortcut)) {
            ShortcutButton(shortcut: shortcut, model: model, isWide: false)
        }
    }
}

private extension AppleShortcuts {
    /// nil while there is nothing to say about it.
    func detail(_ shortcut: AppleShortcut) -> String? {
        if let run = runs[shortcut.id] { return run.isStopping ? "Stopping" : "Running" }
        return isGone(shortcut) ? "No longer in Shortcuts" : results[shortcut.id]?.text
    }
}

private struct ShortcutButton: View {
    let shortcut: AppleShortcut
    let model: ToolsModel
    let isWide: Bool

    var body: some View {
        let isRunning = model.shortcuts.isRunning(shortcut)
        if !isRunning, model.shortcuts.isGone(shortcut), model.options.tools.count > 1 {
            ToolButton(title: "Remove", isWide: isWide) { model.preferences.values.toolsOptions.set(.shortcut(shortcut.id), shown: false) }
                .accessibilityLabel("Remove \(shortcut.name)")
        } else {
            ToolButton(title: isRunning ? "Stop" : "Run", isWide: isWide) { model.shortcuts.toggle(shortcut) }
                .disabled(model.shortcuts.runs[shortcut.id]?.isStopping == true)
                .accessibilityLabel("\(isRunning ? "Stop" : "Run") \(shortcut.name)")
        }
    }
}

/// Reads the list when its page is opened, because that is when somebody may want to choose.
struct ShortcutPicker: View {
    let shortcuts: AppleShortcuts
    @Binding var options: ToolsOptions

    private var others: [AppleShortcut] { shortcuts.all.filter { !options.tools.contains(.shortcut($0.id)) } }

    var body: some View {
        Section {
            if shortcuts.listing == .failed {
                LabeledContent("Could not read your shortcuts") { Button("Try again", action: load) }
            } else if shortcuts.listing != .ready {
                Text("Loading shortcuts").foregroundStyle(.secondary)
            } else if shortcuts.all.isEmpty {
                LabeledContent {
                    Button("Open Shortcuts", action: shortcuts.openApp)
                } label: {
                    Text("No shortcuts on this Mac")
                    Text("Make one in the Shortcuts app of macOS.")
                }
            } else {
                LabeledContent {
                    Menu("Add a shortcut") {
                        ForEach(others) { shortcut in Button(shortcut.name) { options.add(shortcut) } }
                    }
                    .fixedSize()
                    .disabled(others.isEmpty || options.tools.count >= ToolsOptions.limit)
                } label: {
                    Text("A button for one of your shortcuts")
                    if options.tools.count >= ToolsOptions.limit { Text("All six places are taken. Turn one off above first.") }
                }
            }
        } header: { Text("Apple Shortcuts") } footer: {
            SectionNote("It joins the list above. jpy hands a shortcut nothing, neither what you copied nor what you selected. Search finds all of them by name.")
        }
        .onAppear(perform: load)
    }

    private func load() { Task { await shortcuts.load() } }
}
