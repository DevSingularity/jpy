import SwiftUI

/// Reads at a chosen speed, or ends at a chosen time.
struct PacePane: View {
    let model: PrompterModel
    @State private var entry = ""
    @FocusState private var isTyping: Bool

    private var words: Int { model.layout.words }
    private var length: Int? { model.script.length }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Segments(options: [(false, "Speed"), (true, "Fit to time")], selection: fits)
                Spacer(minLength: 0)
                Button("Done") { commit(); model.pane = .reading }.buttonStyle(IslandButtonStyle(kind: .filled))
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                IconButton(symbol: "minus", label: length == nil ? "Slower" : "Shorter") { change(by: -1) }
                if length == nil {
                    Text("\(Int(model.speed)) wpm").font(.islandValue).contentTransition(.numericText()).frame(width: 110)
                        .accessibilityLabel("\(Int(model.speed)) words per minute")
                } else {
                    TextField("2:00", text: $entry)
                        .textFieldStyle(.plain)
                        .font(.islandValue)
                        .multilineTextAlignment(.center)
                        .focused($isTyping)
                        .onSubmit(commit)
                        .frame(width: 110, height: 32)
                        .background(Theme.raised, in: .rect(cornerRadius: 10, style: .continuous))
                        .accessibilityLabel("Target length")
                }
                IconButton(symbol: "plus", label: length == nil ? "Faster" : "Longer") { change(by: 1) }
            }
            Spacer(minLength: 0)
            Text(summary)
                .font(.islandCaption)
                .foregroundStyle(model.isTooFast ? Theme.orange : Theme.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Theme.content, value: model.speed)
        .onAppear(perform: showLength)
        .onChange(of: length) { showLength() }
        .onChange(of: isTyping) { if !isTyping { commit() } }
    }

    private var fits: Binding<Bool> {
        Binding { length != nil } set: { fits in
            // Starts from the current reading time, on a round quarter minute.
            let now = Pace.seconds(words: words, speed: model.speed)
            model.setLength(fits ? max(15, (now + 7) / 15 * 15) : nil)
        }
    }

    private var summary: String {
        guard let length else { return "\(words.formatted()) words take \(TimerFormat.clock(Pace.seconds(words: words, speed: model.speed)))." }
        let speed = Int(model.speed.rounded()).formatted()
        guard model.isTooFast else { return "\(words.formatted()) words at \(speed) a minute." }
        let surplus = Pace.surplus(words: words, seconds: length).formatted()
        return "Needs \(speed) words a minute, too fast to say. Cut about \(surplus) words or take longer."
    }

    private func change(by direction: Int) {
        guard let length else { return model.changeSpeed(by: Double(direction) * Pace.step) }
        model.setLength(length + direction * 15)
    }

    private func commit() {
        guard length != nil else { return }
        if let seconds = Pace.parse(entry) { model.setLength(seconds) }
        showLength()
    }

    private func showLength() { entry = length.map(TimerFormat.clock) ?? "" }
}
