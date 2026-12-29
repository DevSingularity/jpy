import SwiftUI

struct NoteFooter: View {
    let model: NotesModel
    let state: NotchState
    let size: ActivitySize
    @Binding var showsList: Bool

    var body: some View {
        HStack(spacing: 4) {
            if size == .half, model.notes.count > 1 {
                NoteActionButton(symbol: "list.bullet", title: position, label: showsList ? "Back to the note" : "All notes",
                                 tint: showsList ? Theme.yellow : Theme.secondary, showsTitle: true) { showsList.toggle() }
            }
            status
            Spacer(minLength: 4)
            if model.canUndoClear {
                NoteActionButton(symbol: "arrow.uturn.backward", title: "Undo", label: "Bring the note back", tint: Theme.yellow, showsTitle: true,
                                 action: model.undoClear)
            }
            NoteActionButton(symbol: "plus", title: "New", label: "New note", showsTitle: size == .full) {
                model.add()
                showsList = false
            }
            .disabled(model.notes.count == 1 && model.text.isEmpty)
            NoteActionButton(symbol: "trash", title: "Delete", label: model.notes.count > 1 ? "Delete this note" : "Clear the note", action: model.clear)
                .disabled(!model.canClear || model.isUnreadable)
            NoteActionButton(symbol: "square.and.arrow.down", title: "Export", label: "Save as a text file") { model.export(state: state) }
                .disabled(!model.canCopy)
            NoteActionButton(symbol: model.justCopied ? "checkmark" : "doc.on.doc", title: model.justCopied ? "Copied" : "Copy",
                             label: model.justCopied ? "Copied" : "Copy all text", tint: model.justCopied ? Theme.yellow : Theme.secondary,
                             showsTitle: size == .full) { model.copyAll() }
                .disabled(!model.canCopy)
        }
    }

    private var position: String {
        "\((model.notes.firstIndex { $0.id == model.selectedID } ?? 0) + 1) of \(model.notes.count)"
    }

    @ViewBuilder
    private var status: some View {
        if let error = model.saveError {
            NoteActionButton(symbol: "exclamationmark.circle.fill", title: "Not saved", label: "Not saved. \(error) Try again", tint: Theme.red,
                             showsTitle: true, action: model.flush)
        } else if size == .full || model.notes.count == 1 || !model.canUndoClear, let count = model.counterText {
            Text(count).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
    }
}

struct NoteActionButton: View {
    let symbol: String
    let title: String
    let label: String
    var tint = Theme.secondary
    var showsTitle = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 14)
                if showsTitle { Text(title).font(.islandCaption).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(hovering && isEnabled ? Theme.primary : tint)
            .padding(.horizontal, showsTitle ? 8 : 0)
            .frame(minWidth: 24, minHeight: 24)
            .background(hovering && isEnabled ? Theme.raisedHover : showsTitle ? Theme.raised : .clear, in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.content, value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}
