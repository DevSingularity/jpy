import AppKit
import SwiftUI

struct ScriptEditor: View {
    @Bindable var model: PrompterModel
    let state: NotchState
    let isFull: Bool
    @FocusState private var isFocused: Bool
    @FocusState private var isNaming: Bool
    @Environment(\.undoManager) private var undoManager
    @State private var typed: String?

    var body: some View {
        VStack(spacing: 6) {
            TextField(model.script.name, text: Binding { model.script.title } set: { model.rename($0) })
                .textFieldStyle(.plain)
                .font(.islandTitle)
                .truncationMode(.tail)
                .focused($isNaming)
                .accessibilityLabel("Title")
                .easyToClick { isNaming = true }
            TextEditor(text: Binding { model.text } set: { typed = $0; model.text = $0 })
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .lineSpacing(2)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.automatic)
                .tint(Theme.primary)
                .focused($isFocused)
                // Undo steps name places in the old text. After another script or an edit elsewhere they can lie past the end, which ends the app.
                .onChange(of: model.text) { _, text in if text != typed { undoManager?.removeAllActions() } }
                // Lines the text up with the footer.
                .padding(.horizontal, -5)
                .overlay(alignment: .topLeading) {
                    if model.text.isEmpty {
                        Text("Write or paste here. Start a line with # to name a part you can jump to. Put notes to yourself in brackets, like [pause].")
                            .font(.islandBody).foregroundStyle(Theme.tertiary).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Script text")
                .accessibilityHint("Text in square brackets and lines that start with a hash sign are shown but not read")
            HStack(spacing: 4) {
                status
                Spacer(minLength: 0)
                if model.replaced != nil {
                    IconButton(symbol: "arrow.uturn.backward", label: "Undo the rewrite", action: model.undoRewrite)
                }
                if model.canRewrite {
                    MenuButton(symbol: "wand.and.stars", label: "Rewrite", state: state) {
                        RewriteKind.allCases.filter { $0 != .fit || model.script.length != nil }.map { kind in
                            ActionMenuItem(title: kind.title) { model.startRewrite(kind, holding: state) }
                        }
                    }
                }
                IconButton(symbol: "trash", label: "Delete script", action: model.removeScript)
                Button("Done") { model.isEditing = false }.buttonStyle(IslandButtonStyle(kind: .filled)).padding(.leading, 2)
            }
        }
        .onAppear { isFocused = true }
    }

    @ViewBuilder
    private var status: some View {
        if let failure = model.archive.saveFailure {
            Button(action: model.archive.flush) {
                Label("Not saved", systemImage: "exclamationmark.circle.fill").font(.islandCaption).foregroundStyle(Theme.red).frame(height: 24)
            }
            .buttonStyle(ChipStyle(fill: .clear))
            .help("\(failure) Click to try again.")
        } else {
            let words = model.layout.words
            let time = TimerFormat.clock(Pace.seconds(words: words, speed: model.speed))
            Text("\(words == 1 ? "1 word" : "\(words.formatted()) words")\(isFull ? ", \(time)" : "")")
                .font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
    }
}
