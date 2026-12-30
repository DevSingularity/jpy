import SwiftUI

/// What other programs are doing. One gets the whole card, several are a list.
struct ProgressPane: View {
    let folder: ProgressFolder
    var columns = 1
    var trailing: CGFloat = 0
    @Environment(\.openURL) private var openURL

    var body: some View {
        // Ticks only while something runs.
        if let running = folder.entries.first(where: { $0.state == .running }) {
            TimelineView(.periodic(from: running.began, by: 1)) { content(at: $0.date) }
        } else {
            content(at: .now)
        }
    }

    @ViewBuilder
    private func content(at now: Date) -> some View {
        if folder.entries.count == 1, let entry = folder.entries.first {
            card(entry, now: now).overlay(alignment: .topTrailing) {
                IconButton(symbol: "xmark", label: "Remove \(entry.title)") { folder.remove(entry) }.offset(x: 6 - trailing, y: -6)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Progress").font(.islandTitle).foregroundStyle(Theme.secondary).tileHeader()
                FadingScroll(bleeds: true) {
                    LazyVStack(spacing: 4) {
                        ForEach(folder.entries) { entry in ProgressRow(entry: entry, now: now) { folder.remove(entry) } }
                    }
                }
            }
        }
    }

    private func card(_ entry: ProgramProgress, now: Date) -> some View {
        var card = entry.card
        card.symbol = entry.symbol
        card.value = entry.card.value ?? entry.percent ?? entry.word
        card.gauge = entry.state == .running ? entry.progress ?? entry.card.gauge : nil
        return ScriptCardView(card: card, title: entry.title, tint: entry.tint, status: TimerFormat.clock(entry.seconds(at: now)),
                              spokenStatus: entry.spokenTime(at: now), columns: columns, trailing: trailing + 22, action: entry.card.link.map { .open($0, with: openURL) })
    }
}

extension ScriptCardView.Action {
    static func open(_ link: URL, with openURL: OpenURLAction) -> Self {
        .init(title: "Open \(link.host(percentEncoded: false) ?? "link")", symbol: "arrow.up.right") { openURL(link) }
    }
}

private struct ProgressRow: View {
    let entry: ProgramProgress
    let now: Date
    let remove: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 8) {
            if let link = entry.card.link {
                Button { openURL(link) } label: { line }
                    .buttonStyle(BareButtonStyle())
                    .accessibilityLabel(entry.title)
                    .accessibilityValue(spoken)
                    .accessibilityAddTraits(.isLink)
                    .help("Open \(link.host(percentEncoded: false) ?? "link")")
            } else {
                line.spoken(entry.title, value: spoken)
            }
            IconButton(symbol: "xmark", label: "Remove \(entry.title)", tint: Theme.tertiary, action: remove).padding(.trailing, -6)
        }
    }

    private var detail: String { [entry.card.value ?? entry.percent ?? (entry.state == .running ? nil : entry.word), TimerFormat.clock(entry.seconds(at: now))].compactMap { $0 }.joined(separator: " · ") }
    private var spoken: String { "\(entry.card.value ?? entry.percent ?? entry.word), \(entry.spokenTime(at: now))" }

    private var line: some View {
        HStack(spacing: 8) {
            CompactGlyph(item: CompactItem(activity: .script, symbol: entry.symbol, tint: entry.tint, text: "", progress: entry.state == .running ? entry.progress : nil))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.title).font(.islandBody).foregroundStyle(Theme.primary).truncationMode(.middle)
                Text(detail).font(.islandCaption).foregroundStyle(entry.state == .failed ? entry.tint : Theme.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(height: 32)
        .contentShape(.rect)
    }
}

extension ProgramProgress {
    var symbol: String {
        switch state {
        case .running: card.symbol ?? "hourglass"
        case .done: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        }
    }

    var tint: Color {
        switch state {
        case .running: card.needsYou ? Theme.orange : ActivityID.script.tint
        case .done: Theme.green
        case .failed: Theme.red
        }
    }

    func spokenTime(at now: Date) -> String {
        let time = TimerFormat.spoken(seconds(at: now))
        return state == .running ? "for \(time)" : "after \(time)"
    }

    static func samples(now: Date = .now) -> [ProgramProgress] {
        func sample(_ name: String, _ text: String, began: TimeInterval, saved: TimeInterval = 1) -> ProgramProgress? {
            ProgramProgress(id: name + ".json", data: Data(text.utf8), created: now - began, saved: now - saved)
        }
        return [
            sample("build", #"{"card":1,"title":"Build","progress":0.64,"rows":[{"label":"Step","value":"Linking"},{"label":"Folder","value":"jpy"}]}"#, began: 151.4),
            sample("backup", #"{"card":1,"title":"Photo backup","progress":0.31}"#, began: 725.4),
            sample("tests", #"{"card":1,"title":"Tests","failed":true,"value":"2 of 418 failed"}"#, began: 260, saved: 170),
            sample("film", #"{"card":1,"title":"Film export","done":true}"#, began: 900, saved: 400),
        ].compactMap { $0 }
    }
}
