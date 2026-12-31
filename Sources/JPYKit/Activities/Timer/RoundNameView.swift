import SwiftUI

/// Asks for a name without getting in the way of a round that needs none.
struct RoundNameButton: View {
    static let question = "What are you working on?"

    let model: TimerModel
    let isFull: Bool

    private var name: String? { RoundName.clean(model.name) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if isFull { line }
            IconButton(symbol: "pencil", label: name.map { "Working on \($0)" } ?? Self.question, tint: name == nil ? Theme.secondary : Theme.orange, action: open)
        }
    }

    private var line: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "pencil").font(.system(size: 12, weight: .semibold)).foregroundStyle(name == nil ? Theme.secondary : Theme.orange).accessibilityHidden(true)
                Text(name.map { NextEvent.short($0, limit: 28) } ?? Self.question).font(.islandBody).foregroundStyle(name == nil ? Theme.secondary : Theme.primary).fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
        }
        .buttonStyle(ChipStyle(fill: .clear, radius: 14))
        .help("Name this round")
        .accessibilityLabel(name.map { "Working on \($0)" } ?? Self.question)
    }

    private func open() { model.isNaming = true }
}

/// Return starts the round. Escape goes back to the lengths and keeps the name.
struct RoundNameField: View {
    @Bindable var model: TimerModel
    @FocusState private var isFocused

    var body: some View {
        TextField(RoundNameButton.question, text: $model.name, prompt: Text(""))
            .textFieldStyle(.plain)
            .font(.islandTitle)
            .focused($isFocused)
            .onSubmit(model.startFocus)
            .accessibilityLabel(RoundNameButton.question)
            // The system draws its own prompt too faint for this surface.
            .background(alignment: .leading) {
                if model.name.isEmpty { Text(RoundNameButton.question).font(.islandTitle).foregroundStyle(Theme.secondary).lineLimit(1).accessibilityHidden(true) }
            }
            .padding(.horizontal, 12)
            .tileField(isFocused: isFocused)
            .onAppear { isFocused = true }
            // Opened again later, the tile starts with the lengths and does not take the keyboard.
            .onDisappear { model.isNaming = false }
    }
}
