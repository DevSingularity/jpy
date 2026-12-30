import SwiftUI

struct NotesView: View {
    @Bindable var model: NotesModel
    let state: NotchState
    let size: ActivitySize
    /// Half tiles have no room for a list beside the text, so it takes its place.
    @State private var showsList = false

    init(model: NotesModel, state: NotchState, size: ActivitySize) {
        self.model = model
        self.state = state
        self.size = size
    }

    private var hasSeveral: Bool { model.notes.count > 1 }

    var body: some View {
        Tile(padding: 0) {
            HStack(spacing: 0) {
                if size == .full, hasSeveral {
                    NoteList(model: model) {}.frame(width: 168).focusSection()
                    Rectangle().fill(Theme.raised).frame(width: 1)
                }
                VStack(spacing: 0) {
                    if size == .half, hasSeveral, showsList {
                        NoteList(model: model) { showsList = false }
                    } else {
                        editor.padding(.horizontal, Theme.margin).padding(.top, 12)
                    }
                    Rectangle().fill(Theme.raised).frame(height: 1).padding(.horizontal, Theme.margin)
                    NoteFooter(model: model, state: state, size: size, showsList: $showsList)
                        .padding(.leading, Theme.margin).padding(.trailing, size == .full ? Theme.margin : 10)
                        .frame(height: 36)
                }
            }
        }
        .onDisappear { model.setFocused(false, state: state) }
    }

    @ViewBuilder
    private var editor: some View {
        if case .unreadable(let message) = model.loadState {
            Notice(symbol: "exclamationmark.triangle.fill", title: "Could not read this note", message: message,
                   actionTitle: "Try again", action: model.retryLoad)
        } else {
            PlainTextEditor(
                text: $model.text,
                document: model.selectedID,
                cursor: model.cursor,
                fontSize: model.options.textSize.points(size),
                placeholder: "Write a note, or a sum such as 12 * 3 =",
                checksSpelling: model.options.checksSpelling,
                onCursorChange: { model.cursor = $0 },
                onSizeStep: model.stepTextSize,
                onFocusChange: { model.setFocused($0, state: state) },
                onUse: { model.editor = $0 }
            )
        }
    }
}

private struct NoteList: View {
    let model: NotesModel
    let onPick: () -> Void
    @FocusState private var focused: Int?

    var body: some View {
        FadingScroll {
            LazyVStack(spacing: 2) {
                ForEach(model.notes) { note in
                    NoteRow(title: note.title, isSelected: note.id == model.selectedID) {
                        model.select(note.id)
                        onPick()
                    }
                    .focused($focused, equals: note.id)
                }
            }
            .arrowKeys(through: model.notes.map(\.id), focus: $focused)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
        }
    }
}

private struct NoteRow: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.islandBody)
                .foregroundStyle(isSelected ? Theme.primary : Theme.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(isSelected ? Theme.raisedHover : hovering ? Theme.raised : .clear, in: .rect(cornerRadius: 8, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
