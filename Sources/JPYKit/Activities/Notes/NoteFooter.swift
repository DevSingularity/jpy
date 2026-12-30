import SwiftUI

struct NoteFooter: View {
    let model: NotesModel
    let state: NotchState
    let size: ActivitySize
    @Binding var showsList: Bool

    var body: some View {
        HStack(spacing: 2) {
            if size == .half, model.notes.count > 1 {
                NoteActionButton(symbol: "list.bullet", title: position, label: showsList ? "Back to the note" : "All notes",
                                 tint: showsList ? Theme.yellow : Theme.secondary, showsTitle: true) { showsList.toggle() }
            }
            status
            Spacer(minLength: 4)
            if model.canUndoClear {
                NoteActionButton(symbol: "arrow.uturn.backward", title: "Undo", label: "Bring the note back", tint: Theme.primary,
                                 showsTitle: size == .full || model.notes.count == 1,
                                 action: model.undoClear)
            }
            if size == .full || !showsList {
                NoteActionButton(symbol: "checklist", title: "Checklist", label: "Turn lines into a checklist") { model.editor?.toggleChecklist() }
                    .disabled(model.isUnreadable)
            }
            NoteActionButton(symbol: model.justCopied ? "checkmark" : "doc.on.doc", title: model.justCopied ? "Copied" : "Copy",
                             label: model.justCopied ? "Copied" : "Copy all text", tint: model.justCopied ? Theme.yellow : Theme.secondary) { model.copyAll() }
                .disabled(!model.canCopy)
            if size == .full {
                NoteActionButton(symbol: "square.and.arrow.down", title: "Export", label: "Save as a text file") { model.export(state: state) }
                    .disabled(!model.canCopy)
            }
            NoteActionButton(symbol: "trash", title: "Delete", label: model.folder != nil ? "Move this note to the Trash" : model.notes.count > 1 ? "Delete this note" : "Clear the note", action: model.clear)
                .disabled(!model.canClear || model.isUnreadable)
            NoteActionButton(symbol: GlobalAction.today.symbol, title: "Today", label: "Today's note") {
                model.openToday()
                showsList = false
            }
            .disabled(hasNoPlace)
            NoteActionButton(symbol: "plus", title: "New", label: "New note") {
                model.add()
                showsList = false
            }
            .disabled(hasNoPlace || model.notes.count == 1 && model.text.isEmpty && !model.isUnreadable)
        }
    }

    /// The folder is still being looked up, or it cannot be opened.
    private var hasNoPlace: Bool { model.isWaiting || model.folderFailure != nil }

    private var position: String {
        "\((model.notes.firstIndex { $0.id == model.selectedID } ?? 0) + 1)/\(model.notes.count)"
    }

    @ViewBuilder
    private var status: some View {
        if let error = model.saveError {
            NoteActionButton(symbol: "exclamationmark.triangle.fill", title: "Not saved", label: "Not saved. \(error) Try again", tint: Theme.red,
                             showsTitle: true, action: model.flush)
        } else if model.keptBoth {
            Text("Both kept").font(.islandCaption).foregroundStyle(Theme.yellow).lineLimit(1).fixedSize().padding(.leading, size == .half && model.notes.count > 1 ? 6 : 0)
                .help("Another app changed this note too. Its text is a note of its own.")
                .accessibilityLabel("Both kept. Another app changed this note too. Its text is a note of its own.")
        } else if !model.isUnreadable, size == .full || model.notes.count == 1 || !model.canUndoClear, let count = model.counterText {
            ViewThatFits(in: .horizontal) {
                Text(count).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1).fixedSize()
                    .padding(.leading, size == .half && model.notes.count > 1 ? 6 : 0)
                Color.clear.frame(width: 0, height: 0)
            }
        }
    }
}

/// A chip with its name where there is room, otherwise the usual icon button.
struct NoteActionButton: View {
    let symbol: String
    let title: String
    let label: String
    var tint = Theme.secondary
    var showsTitle = false
    let action: () -> Void

    var body: some View {
        if showsTitle {
            Button(action: action) {
                HStack(spacing: 4) {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 14)
                    Text(title).font(.islandCaption).lineLimit(1).fixedSize()
                }
                .foregroundStyle(tint)
                .padding(.horizontal, 8)
                .frame(height: 24)
            }
            .buttonStyle(ChipStyle())
            .help(label)
            .accessibilityLabel(label)
        } else {
            IconButton(symbol: symbol, label: label, tint: tint, action: action)
        }
    }
}
