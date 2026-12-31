import SwiftUI

/// Shown keys are also buttons, so everything works with the pointer.
struct ClipboardHints: View {
    let model: ClipboardModel
    let perform: (ClipboardCommand) -> Void

    var body: some View {
        HStack(spacing: 2) {
            switch model.finder.pane {
            case .preview: if !model.finder.chosenIDs.isEmpty { together } else { browsing }
            case .actions:
                hint("↩", "Choose", .use)
                hint("esc", "Back", .escape)
                Spacer(minLength: 0)
            case .forms:
                switch model.rewriteStep {
                case .paste:
                    hint("↩", model.verbs.use, .use)
                    if let other = model.verbs.other { hint("⌘↩", other, .useOther) }
                case .tryAgain: hint("↩", "Try again", .use)
                case .nothing: EmptyView()
                }
                hint("esc", model.isRewriting ? "Stop" : "Back", .escape)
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
    private var together: some View {
        let count = model.finder.chosen.count, verbs = model.verbs
        hint("↩", "\(verbs.use) \(count)", .use)
        if let other = verbs.other { hint("⌘↩", "\(other) \(count)", .useOther) }
        hint("⌘J", "\(verbs.use) as", .forms)
        hint("⌘D", model.finder.selected.map { model.finder.chosenIDs.contains($0.id) } == true ? "Leave out" : "Add", .mark)
        hint("esc", "Choose none", .escape)
        Spacer(minLength: 0)
        hint("⌘⌫", "Delete \(count)", .delete)
    }

    @ViewBuilder
    private var browsing: some View {
        let item = model.finder.selected, verbs = model.verbs
        if let item {
            hint("↩", verbs.use, .use)
            if let other = verbs.other { hint("⌘↩", other, .useOther) }
            if let other = item.other(pastesPlain: model.options.pastesPlain) { hint("⇧↩", "\(verbs.use) \(other)", .usePlain) } else { hint("⌘D", "Choose several", .mark) }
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
