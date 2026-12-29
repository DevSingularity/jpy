import AppKit
import SwiftUI

struct ScriptEditor: View {
    @Bindable var model: PrompterModel
    let isFull: Bool
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            TextEditor(text: $model.text)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .lineSpacing(2)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.automatic)
                .tint(Theme.primary)
                .focused($isFocused)
                // Lines the text up with the footer.
                .padding(.horizontal, -5)
                .accessibilityLabel("Script text")
            HStack(spacing: 6) {
                status
                Spacer(minLength: 0)
                if model.replaced != nil {
                    Button("Undo", action: model.undoReplace).buttonStyle(IslandButtonStyle())
                } else {
                    Button(isFull ? "Replace with clipboard" : "Replace") { model.replace(with: NSPasteboard.general.string(forType: .string)) }
                        .buttonStyle(IslandButtonStyle())
                        .help("Replace the script with the text on the clipboard")
                }
                Button("Done") { model.isEditing = false }.buttonStyle(IslandButtonStyle(kind: .filled))
            }
        }
        .onAppear { isFocused = true }
    }

    @ViewBuilder
    private var status: some View {
        if let failure = model.saveFailure {
            Button(action: model.flush) {
                Label("Not saved", systemImage: "exclamationmark.circle.fill").font(.islandCaption).foregroundStyle(Theme.red).frame(height: 24)
            }
            .buttonStyle(ChipStyle(fill: .clear))
            .help("\(failure) Click to try again.")
        } else {
            let words = model.layout.words
            Text(words == 1 ? "1 word" : "\(words) words").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
    }
}
