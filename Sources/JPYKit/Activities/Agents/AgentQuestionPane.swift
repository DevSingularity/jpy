import SwiftUI

/// One question with everything that would run. Allow unlocks once the end has been on screen.
struct AgentQuestionPane: View {
    let live: AgentLive
    let session: LiveSession
    let question: AgentQuestion
    let others: Int
    let size: ActivitySize
    let showList: () -> Void
    @State private var hasSeenEnd = false
    /// A new question can appear under a finger that is already on its way.
    @State private var isSettled = false

    private static let settle = Duration.milliseconds(700)

    var body: some View {
        VStack(spacing: 5) {
            header
            content
            buttons
        }
        .task {
            try? await Task.sleep(for: Self.settle)
            isSettled = !Task.isCancelled
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.orange)
                .accessibilityHidden(true)
            Text(session.project)
                .font(.islandTitle)
                .foregroundStyle(Theme.primary)
                .truncationMode(.middle)
            Text([session.id.tool.title, question.request.map { UntrustedText.name($0.name, limit: 40) }].compactMap { $0 }.joined(separator: " · "))
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            Button(action: showList) {
                HStack(spacing: 4) {
                    if others > 0 { Text("+\(others)") }
                    Image(systemName: "list.bullet")
                }
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
                .frame(minWidth: 24, minHeight: 24)
                .contentShape(.rect)
                .fixedSize()
            }
            .buttonStyle(.plain)
            .help("All sessions")
            .accessibilityLabel(others > 0 ? "All sessions, \(others) more waiting" : "All sessions")
        }
        .lineLimit(1)
        .frame(height: 22)
    }

    @ViewBuilder
    private var content: some View {
        if let request = question.request, request.isReadable {
            AgentRequestText(request: request, folder: session.folder, hasSeenEnd: $hasSeenEnd)
        } else {
            Text(question.request == nil ? "It waits for you in the terminal." : "Too long to read here. See it in the terminal.")
                .font(.islandBody)
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            if question.canAnswer {
                IconButton(symbol: "macwindow", label: "Answer in the terminal") { live.show(session) }
                if hasSeenEnd { remaining } else { hint("Scroll to the end") }
                Spacer(minLength: 0)
                Button("Deny") { live.answer(question, allow: false) }
                    .disabled(!isSettled)
                Button("Allow") { live.answer(question, allow: true) }
                    .disabled(!isSettled || !hasSeenEnd)
                    .help(hasSeenEnd ? "Allow this once" : "Scroll to the end first")
            } else {
                hint(size == .full ? "Only the terminal can answer this now" : "Answer in the terminal")
                Spacer(minLength: 0)
                IconButton(symbol: "xmark", label: "Dismiss") { live.dismiss(question) }
                Button("Show") { live.show(session) }
                    .help("Show the terminal")
            }
        }
        .buttonStyle(IslandButtonStyle())
        .frame(height: 32)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
    }

    @ViewBuilder
    private var remaining: some View {
        if let until = question.until {
            TimelineView(.periodic(from: .now, by: 1)) { time in
                let seconds = max(0, Int(until.timeIntervalSince(time.date).rounded(.up)))
                hint(size == .full ? "The terminal asks in \(seconds)s" : "\(seconds)s")
                    .help("After that, only the terminal can answer.")
                    .accessibilityLabel("The terminal asks in \(seconds) seconds")
            }
        }
    }
}

/// The request in full: the command first, then the tool, the folder and every other field.
private struct AgentRequestText: View {
    let request: AgentRequest
    let folder: String
    @Binding var hasSeenEnd: Bool

    private let space = "agent-request"

    var body: some View {
        GeometryReader { viewport in
            FadingScroll {
                Text(text)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background {
                        GeometryReader { Color.clear.preference(key: RequestEnd.self, value: $0.frame(in: .named(space)).maxY) }
                    }
            }
            .coordinateSpace(.named(space))
            .onPreferenceChange(RequestEnd.self) { end in
                if end > 0, end <= viewport.size.height + 1 { hasSeenEnd = true }
            }
        }
        .background(Theme.raised, in: .rect(cornerRadius: 10, style: .continuous))
        .clipShape(.rect(cornerRadius: 10, style: .continuous))
    }

    private var text: AttributedString {
        let isCommand = request.fields.first?.name == "command"
        let place = AgentRequest.Field(name: "folder", value: folder.isEmpty ? "unknown" : NSString(string: folder).abbreviatingWithTildeInPath)
        // The header has no room for every tool name.
        let tool = request.name == "Bash" ? [] : [AgentRequest.Field(name: "tool", value: request.name)]
        let named = (tool + [place] + request.fields.dropFirst(isCommand ? 1 : 0)).map(named)
        let lines = (isCommand ? [value(request.fields[0].value)] : []) + named
        return lines.dropFirst().reduce(lines[0]) { $0 + "\n" + $1 }
    }

    private func named(_ field: AgentRequest.Field) -> AttributedString {
        var name = AttributedString("\(UntrustedText.name(field.name)): ")
        name.foregroundColor = Theme.secondary
        return name + value(field.value)
    }

    private func value(_ text: String) -> AttributedString { UntrustedText(text).attributed }
}

private struct RequestEnd: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
