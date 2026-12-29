import SwiftUI

/// Shown keys are also buttons, so everything works with the pointer.
struct ClipboardHints: View {
    let model: ClipboardModel
    let perform: (ClipboardCommand) -> Void

    var body: some View {
        HStack(spacing: 2) {
            switch model.finder.pane {
            case .preview: browsing
            case .actions:
                hint("↩", "Choose", .use)
                hint("esc", "Back", .escape)
                Spacer(minLength: 0)
            case .edit:
                hint("⌘↩", model.verbs.use, .use)
                if let other = model.verbs.other { hint("⇧⌘↩", other, .useOther) }
                hint("esc", "Cancel", .escape)
                Spacer(minLength: 0)
            case .name, .snippet:
                hint("↩", "Save", .use)
                hint("esc", "Cancel", .escape)
                Spacer(minLength: 0)
            }
        }
        .frame(height: 24)
    }

    @ViewBuilder
    private var browsing: some View {
        let item = model.finder.selected, verbs = model.verbs
        if let item {
            hint("↩", verbs.use, .use)
            if let other = verbs.other { hint("⌘↩", other, .useOther) }
            if let other = item.other(pastesPlain: model.options.pastesPlain) { hint("⇧↩", "\(verbs.use) \(other)", .usePlain) }
            hint("⌘P", item.isPinned ? "Unpin" : "Pin", .pin)
            hint("⌘K", "Actions", .actions)
        }
        Spacer(minLength: 0)
        if let message = model.message {
            Text(message).font(.islandCaption).foregroundStyle(Theme.cyan).padding(.trailing, 5)
        } else if let last = model.deleted.last {
            hint("⌘Z", last.count == 1 ? "Undo delete" : "Undo delete of \(last.count)", .undo)
        } else {
            if item != nil { hint("⌘⌫", "Delete", .delete) }
            hint("⇥", "Next kind", .filter(1))
        }
    }

    private func hint(_ keys: String, _ title: String, _ command: ClipboardCommand) -> some View {
        KeyHint(keys: [keys], title: title) { perform(command) }.fixedSize()
    }
}
