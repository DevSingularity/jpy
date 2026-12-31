import AppKit
import SwiftUI

/// An icon button that opens a menu below itself and keeps the panel open meanwhile.
struct MenuButton: View {
    let symbol: String
    let label: String
    let state: NotchState
    var isSelected = false
    let items: () -> [NSMenuItem]
    @State private var anchor = MenuSpot()

    var body: some View {
        IconButton(symbol: symbol, label: label, tint: isSelected ? Theme.primary : Theme.secondary, isSelected: isSelected, action: open)
            .background { MenuSpotView(anchor: anchor) }
    }

    private func open() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.items = items()
        anchor.open(menu, holding: state)
    }
}

/// Switches scripts and adds new ones.
struct ScriptMenu: View {
    let model: PrompterModel
    let state: NotchState

    var body: some View {
        MenuButton(symbol: "list.bullet", label: model.hasParts ? "Parts and scripts" : "Scripts", state: state, items: items)
    }

    private func items() -> [NSMenuItem] {
        let library = model.archive.library
        let scripts = library.scripts.map { script in
            let item = ActionMenuItem(title: Self.shortened(script.name)) { model.select(script.id) }
            item.state = script.id == library.selectedID ? .on : .off
            item.toolTip = script.name
            return item
        }
        let word = model.currentWord(at: model.playback.position), current = model.layout.part(at: word)
        let parts = model.layout.parts.enumerated().compactMap { index, part in
            part.title.map { title in
                let item = ActionMenuItem(title: Self.shortened(title)) { model.go(to: part.word) }
                item.state = index == current ? .on : .off
                return item
            }
        }
        let stops = ActionMenuItem(title: "Stop after each part") { model.toggleStops() }
        stops.state = model.options.stopsAfterParts ? .on : .off
        var items: [NSMenuItem] = (parts.count > 1 ? [.sectionHeader(title: "Go to")] + parts + [.separator(), stops] + [.sectionHeader(title: "Scripts")] : []) + scripts + [
            .separator(),
            ActionMenuItem(title: "New script") { model.add(PrompterScript()) },
            ActionMenuItem(title: "Paste as new script") { model.paste(Clipboard.general.string(forType: .string)) },
            ActionMenuItem(title: "Import files…") { ScriptPicker.open(model: model, state: state) },
        ]
        if let removed = model.removed {
            items.append(ActionMenuItem(title: "Put back “\(Self.shortened(removed.script.name))”", run: model.putBack))
        }
        return items
    }

    static func shortened(_ name: String) -> String { name.count > 42 ? name.prefix(40).trimmingCharacters(in: .whitespaces) + "…" : name }
}

@MainActor
enum ScriptPicker {
    static func open(model: PrompterModel, state: NotchState) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ScriptImport.types
        panel.allowsMultipleSelection = true
        panel.prompt = "Import"
        panel.message = "Choose text, Markdown, RTF, Word or PowerPoint files"
        // The island floats above the menu bar and would cover the panel.
        if let window = NSApp.windows.first(where: { $0 is NotchPanel }) { panel.level = .init(rawValue: window.level.rawValue + 1) }
        state.holds += 1
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { response in
            MainActor.assumeIsolated {
                state.holds -= 1
                if response == .OK { Task { await model.open(files: panel.urls) } }
            }
        }
    }
}
