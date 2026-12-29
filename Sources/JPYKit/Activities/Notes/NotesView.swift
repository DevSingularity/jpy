import SwiftUI

struct NotesView: View {
    @Bindable var model: NotesModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile {
            if case .unreadable(let message) = model.loadState {
                Notice(
                    symbol: "exclamationmark.triangle",
                    title: "Could not read note",
                    message: message,
                    actionTitle: "Try again",
                    action: model.retryLoad
                )
            } else {
                VStack(spacing: 0) {
                    PlainTextEditor(
                        text: $model.text,
                        fontSize: size == .full ? 13 : 12,
                        placeholder: size == .full ? "Write a quick note. Saved automatically." : "Write a quick note...",
                        onFocusChange: { focused in
                            model.setFocused(focused, state: state)
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Divider()
                        .overlay(Color.white.opacity(0.08))
                        .padding(.vertical, 5)

                    footer
                        .frame(height: 24)
                }
                .onDisappear {
                    model.setFocused(false, state: state)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            statusText
            Spacer(minLength: 4)
            if model.canUndoClear {
                NoteActionButton(
                    symbol: "arrow.uturn.backward",
                    title: "Undo",
                    tint: Theme.yellow,
                    showsTitle: true,
                    accessibilityLabel: "Undo clear",
                    action: model.undoClear
                )
            } else {
                NoteActionButton(
                    symbol: "trash",
                    title: "Clear",
                    tint: Theme.secondary,
                    showsTitle: size == .full,
                    accessibilityLabel: "Clear note",
                    action: model.clear
                )
                .disabled(!model.canClear)
            }

            NoteActionButton(
                symbol: model.justCopied ? "checkmark" : "doc.on.doc",
                title: model.justCopied ? "Copied" : (size == .full ? "Copy all" : "Copy"),
                tint: model.justCopied ? Theme.yellow : Theme.secondary,
                showsTitle: size == .full || model.justCopied,
                accessibilityLabel: model.justCopied ? "Copied all text" : "Copy all text",
                action: { model.copyAll() }
            )
            .disabled(!model.canCopy)
        }
    }

    @ViewBuilder
    private var statusText: some View {
        if let error = model.saveError {
            Button(action: model.flush) {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Not saved")
                        .font(.islandCaption)
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.red)
            }
            .buttonStyle(.plain)
            .help(error)
            .accessibilityLabel("Note not saved. Click to retry.")
        } else {
            HStack(spacing: 5) {
                if model.hasPendingSave {
                    Circle()
                        .fill(Theme.yellow.opacity(0.85))
                        .frame(width: 5, height: 5)
                        .accessibilityLabel("Saving")
                }
                Text(model.wordCountText)
                    .font(.islandCaption)
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
            }
        }
    }
}

private struct NoteActionButton: View {
    let symbol: String
    let title: String
    let tint: Color
    let showsTitle: Bool
    let accessibilityLabel: String
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                if showsTitle {
                    Text(title)
                        .font(.islandCaption)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(isHovering && isEnabled ? Theme.primary : tint)
            .padding(.horizontal, showsTitle ? 8 : 0)
            .frame(minWidth: 24, minHeight: 22)
            .background(isHovering && isEnabled ? Theme.raisedHover : Theme.raised, in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(Theme.content, value: isHovering)
        .help(accessibilityLabel)
        .accessibilityLabel(accessibilityLabel)
    }
}
