import SwiftUI

/// Which projects used the limit that is running, in place of the daily chart.
struct AgentProjects: View {
    let spending: AgentSpending?
    let size: ActivitySize
    let showDays: () -> Void

    private static let rows = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            AgentChartHead(title: title, symbol: "chart.bar.fill", label: "Show tokens by day", toggle: showDays)
                .help("Shares of the tokens used on this Mac. The limit can also count other devices.")
            if let spending, !spending.shares.isEmpty {
                VStack(spacing: 0) {
                    ForEach(spending.rows(Self.rows), id: \.name) { row($0.name, $0.part) }
                }
            } else if spending != nil {
                Text("Nothing used yet").font(.islandBody).foregroundStyle(Theme.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var title: String {
        guard let spending else { return "Reading usage" }
        let start = spending.isLimit ? "since \(spending.since.formatted(date: .omitted, time: .shortened))" : "today"
        return size == .full ? "Projects · \(start)" : start.prefix(1).uppercased() + start.dropFirst()
    }

    private func row(_ name: String, _ part: Double) -> some View {
        let percent = part < 0.01 ? "<\(0.01.formatted(.percent))" : part.formatted(.percent.precision(.fractionLength(0)))
        return HStack(spacing: 8) {
            Text(name).font(.islandBody).foregroundStyle(Theme.primary).truncationMode(.middle)
                .frame(maxWidth: size == .full ? 150 : .infinity, alignment: .leading)
            if size == .full { LevelBar(level: part, tint: Theme.violet, height: 4) }
            Text(percent).font(.islandBody).monospacedDigit().foregroundStyle(Theme.secondary)
                .frame(minWidth: 34, alignment: .trailing).fixedSize()
        }
        .lineLimit(1)
        .frame(height: 16)
        .help(name)
        .spoken(name, value: "\(percent) of the tokens")
    }
}

/// The line above the chart, with the way to the other one.
struct AgentChartHead: View {
    let title: String
    var isLit = false
    let symbol: String
    let label: String
    let toggle: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.islandCaption).foregroundStyle(isLit ? Theme.primary : Theme.secondary).lineLimit(1)
            Spacer(minLength: 0)
            if let toggle { IconButton(symbol: symbol, label: label, action: toggle) }
        }
        // As high as its text, so it lines up with the caption beside it. The icon ends on the margin.
        .frame(height: 14)
        .padding(.trailing, toggle == nil ? 0 : -6)
    }
}
