import AppKit
import SwiftUI

/// An icon button that opens a menu below itself and keeps the panel open meanwhile.
struct MenuButton: View {
    let symbol: String
    let label: String
    let state: NotchState
    let items: () -> [NSMenuItem]
    @State private var anchor = Anchor()

    var body: some View {
        IconButton(symbol: symbol, label: label, action: open)
            .background { AnchorView(anchor: anchor) }
    }

    private func open() {
        guard let view = anchor.view else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.items = items()
        state.holds += 1
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -6), in: view)
        state.holds -= 1
    }

    private final class Anchor { weak var view: NSView? }

    private struct AnchorView: NSViewRepresentable {
        let anchor: Anchor
        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            anchor.view = view
            return view
        }
        func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
    }
}

/// Switches scripts and adds new ones.
struct ScriptMenu: View {
    let model: PrompterModel
    let state: NotchState

    var body: some View {
        MenuButton(symbol: "list.bullet", label: "Scripts", state: state, items: items)
    }

    private func items() -> [NSMenuItem] {
        let library = model.archive.library
        let scripts = library.scripts.map { script in
            let item = ActionMenuItem(title: Self.shortened(script.name)) { model.select(script.id) }
            item.state = script.id == library.selectedID ? .on : .off
            item.toolTip = script.name
            return item
        }
        var items: [NSMenuItem] = scripts + [
            .separator(),
            ActionMenuItem(title: "New script") { model.add(PrompterScript()) },
            ActionMenuItem(title: "Paste as new script") { model.paste(NSPasteboard.general.string(forType: .string)) },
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
        panel.message = "Choose text, Markdown or RTF files"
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
