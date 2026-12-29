import SwiftUI

/// Every session on one line: where, which tool, what it does and for how long.
struct AgentSessionList: View {
    let live: AgentLive
    let showsProject: Bool
    let review: (UUID) -> Void

    var body: some View {
        if live.shown.isEmpty {
            Notice(symbol: live.problem == nil ? "terminal" : "exclamationmark.circle",
                   title: live.problem == nil ? "No sessions yet" : "Can’t follow sessions",
                   message: live.problem ?? "They appear here when a tool next does something.")
        } else {
            FadingScroll {
                TimelineView(.periodic(from: .now, by: 20)) { time in
                    VStack(spacing: 2) {
                        ForEach(live.shown) { session in
                            AgentSessionRow(session: session, showsProject: showsProject, now: time.date) {
                                if let question = session.questions.first { review(question.id) } else { live.show(session) }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct AgentSessionRow: View {
    let session: LiveSession
    let showsProject: Bool
    let now: Date
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let status = "\(session.state.title) \(AgentDuration.text(from: session.stateSince, to: now))"
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: session.state.symbol)
                    .font(.system(size: session.state.isDot ? 7 : 12, weight: .semibold))
                    .foregroundStyle(session.state.tint)
                    .frame(width: 16)
                Text(showsProject ? session.project : session.id.tool.title)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.primary)
                    .truncationMode(.middle)
                if showsProject {
                    Text(session.id.tool.title).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
                }
                Spacer(minLength: 4)
                Text(status)
                    .font(.islandCaption)
                    .foregroundStyle(session.state == .waiting ? Theme.orange : Theme.secondary)
                    .fixedSize()
            }
            .lineLimit(1)
            .padding(.leading, 6)
            .padding(.trailing, 8)
            .frame(height: 29)
            .background(hovering ? Theme.raisedHover : .clear, in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.content, value: hovering)
        .help(session.state == .waiting ? "See what it asks" : "Show \(UntrustedText.name(session.folder, limit: 200)) in its terminal")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.project), \(session.id.tool.title), \(status)")
        .accessibilityHint(session.state == .waiting ? "Shows what it asks" : "Shows its terminal")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }
}

enum AgentDuration {
    static func text(from start: Date, to now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(start)) / 60)
        return if minutes < 1 { "now" } else if minutes < 60 { "\(minutes)m" } else { "\(minutes / 60)h \(minutes % 60)m" }
    }
}

private extension LiveSession.State {
    var title: String {
        switch self {
        case .ready: "Ready"
        case .working: "Working"
        case .waiting: "Waiting"
        case .finished: "Done"
        case .failed: "Stopped"
        }
    }

    var symbol: String {
        switch self {
        case .ready: "circle"
        case .working: "circle.fill"
        case .waiting: "hand.raised.fill"
        case .finished: "checkmark"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    var isDot: Bool { self == .ready || self == .working }

    var tint: Color {
        switch self {
        case .ready: Theme.tertiary
        case .working, .finished: Theme.violet
        case .waiting, .failed: Theme.orange
        }
    }
}
