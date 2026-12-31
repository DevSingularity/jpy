import SwiftUI

/// Draws a card: its title, one big fact, a bar or a chart, and rows.
struct ScriptCardView: View {
    struct Action {
        let title: String
        let symbol: String
        let perform: () -> Void
    }

    let card: ScriptCard
    let title: String
    let tint: Color
    /// Short, at the end of the first line, such as "Running".
    var status: String?
    var isWarning = false
    /// Said by VoiceOver in place of a short status, such as "2:31".
    var spokenStatus: String?
    var isTruncated = false
    /// How many cards share the page.
    var columns = 1
    /// For a button beside the title that belongs to the tile.
    var trailing: CGFloat = 0
    /// What a click on the title or the big fact does.
    var action: Action?
    /// For rows that ask for it.
    var runAgain: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @FocusState private var focused: Int?

    private var isNarrow: Bool { columns > 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            headline
            if let level = card.gauge { LevelBar(level: level, tint: tint, height: 4) }
            if !card.chart.isEmpty { chart }
            if !card.rows.isEmpty || isTruncated { rows }
        }
    }

    @ViewBuilder
    private var headline: some View {
        let value = [card.value ?? "", spokenStatus ?? status ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        if let action {
            Button(action: action.perform) { heading }
                .buttonStyle(BareButtonStyle())
                .onHover { isHovering = $0 }
                .onKeyPress(.return) { action.perform(); return .handled }
                .accessibilityLabel("\(action.title), \(title)")
                .accessibilityValue(value)
                .help(action.title)
        } else {
            heading.spoken(title, value: value)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let symbol = card.symbol, !isNarrow {
                    Image(systemName: symbol).font(.islandTitle).foregroundStyle(tint)
                }
                Text(title)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .truncationMode(isNarrow ? .tail : .middle)
                Spacer(minLength: 0)
                // The words would leave no room for the title.
                if status != nil, isWarning, isNarrow {
                    Image(systemName: "exclamationmark.circle.fill").font(.islandTitle).foregroundStyle(tint).help(status ?? "")
                } else if let status {
                    Text(status)
                        .font(.islandCaption)
                        .foregroundStyle(isWarning ? tint : Theme.secondary)
                        .fixedSize()
                }
                // In a narrow column the title needs the room, so it comes with the pointer.
                if let action, !isNarrow || isHovering {
                    Image(systemName: action.symbol)
                        .font(.islandTitle)
                        .foregroundStyle(isHovering ? Theme.primary : Theme.secondary)
                        .frame(width: 28, height: 28)
                } else {
                    Color.clear.frame(width: 6)
                }
            }
            .padding(.trailing, trailing)
            .tileHeader()
            if let value = card.value { bigFact(value) }
        }
        .contentShape([.interaction, .focusEffect], .rect(cornerRadius: 6))
    }

    private func bigFact(_ value: String) -> some View {
        // A date or a sentence reads better small and whole than large and cut off.
        ViewThatFits(in: .horizontal) {
            // Four side by side are never wide enough for all, and two sizes in a row look like a mistake.
            if columns < 4 { Text(value).font(.islandHero).opticalMargin(value).lineLimit(1) }
            Text(value).font(.islandValue).lineLimit(2).minimumScaleFactor(0.8)
        }
        .foregroundStyle(tint)
        .frame(height: 42)
        .contentTransition(card.gauge == nil ? .identity : .numericText())
        .animation(reduceMotion ? nil : Theme.content, value: value)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chart: some View {
        // From zero, so twice as much looks like twice as much.
        let low = min(0, card.chart.min() ?? 0), high = max(0, card.chart.max() ?? 0)
        return SystemAreaGraph(history: card.chart.map { $0 - low }, peak: max(high - low, .leastNonzeroMagnitude), tint: tint, sampleCapacity: card.chart.count)
            .frame(maxHeight: card.rows.isEmpty ? .infinity : 26)
            .spoken("Chart", value: chartRange)
    }

    private var chartRange: String {
        guard let low = card.chart.min(), let high = card.chart.max(), let last = card.chart.last else { return "" }
        func label(_ number: Double) -> String { number.formatted(.number.precision(.significantDigits(1...4))) }
        return "\(label(low)) to \(label(high)), last \(label(last))"
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            FadingScroll(bleeds: true) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(card.rows.enumerated()), id: \.offset) { place, row in
                        if row.startsGroup { Rectangle().fill(Theme.track).frame(height: 1).padding(.vertical, 3).accessibilityHidden(true) }
                        ScriptCardRow(row: row, runAgain: runAgain).focused($focused, equals: place).id(place)
                    }
                    if isTruncated {
                        Text("Output limit reached").font(.islandCaption).foregroundStyle(Theme.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .arrowKeys(through: card.rows.indices.filter { card.rows[$0].acts }, focus: $focused)
            .onChange(of: focused) { if let focused { proxy.scrollTo(focused) } }
        }
    }
}

private struct ScriptCardRow: View {
    let row: ScriptCard.Row
    let runAgain: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var isHovering = false

    private var label: String { row.full ?? row.label }

    var body: some View {
        if row.acts {
            Button(action: act) { line }
                .buttonStyle(BareButtonStyle())
                .onHover { isHovering = $0 }
                .onKeyPress(.return) { act(); return .handled }
                .accessibilityLabel(label)
                .accessibilityValue(row.value ?? "")
                .accessibilityAddTraits(row.link == nil ? [] : .isLink)
                .accessibilityHint(row.link == nil ? "Runs the command again" : "")
                // Where it leads, because the label says whatever the command wants.
                .help((row.full.map { "\($0)\n" } ?? "") + (row.link.map { "Open \($0.host(percentEncoded: false) ?? "link")" } ?? "Run again"))
        } else if row.runsCommand {
            line.spoken(label, value: [row.value, "Does nothing here"].compactMap { $0 }.joined(separator: ", "))
                .help("\(label)\nThis row asks to run a command. jpy only runs what you saved in Settings.")
        } else {
            line.spoken(label, value: row.value ?? "").help(row.value.map { "\(label) | \($0)" } ?? label)
        }
    }

    private func act() {
        if let link = row.link { openURL(link) }
        if row.refreshes { runAgain() }
    }

    private var tint: Color {
        if isHovering { return Theme.primary }
        return row.dye.map { Color(ScriptDye(hex: $0, otherwise: Theme.secondary)) } ?? Theme.secondary
    }

    private var sign: String? {
        if row.link != nil { return "arrow.up.right" }
        return row.refreshes ? "arrow.clockwise" : row.runsCommand ? "terminal" : nil
    }

    private var line: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let symbol = row.symbol { Image(systemName: symbol).font(.islandCaption).frame(width: 16) }
                Text(row.label).lineLimit(1).truncationMode(.middle)
            }
            .foregroundStyle(tint)
            if row.value != nil || sign != nil { Spacer(minLength: 0) }
            if let value = row.value {
                Text(value)
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let sign {
                Image(systemName: sign).font(.system(size: 9, weight: .bold))
                    .foregroundStyle(isHovering ? Theme.primary : row.acts ? Theme.secondary : Theme.tertiary)
            }
        }
        .font(.islandBody)
        .padding(.leading, CGFloat(row.indent) * 4)
        .frame(minHeight: row.acts ? 20 : nil)
        .contentShape([.interaction, .focusEffect], .rect(cornerRadius: 6))
    }
}
