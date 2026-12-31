import SwiftUI

struct PullList: View {
    let items: [PullRequest]
    var heading: String?
    let empty: String
    @FocusState private var focused: PullRequest.ID?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let heading {
                Text(heading).font(.islandTitle).foregroundStyle(Theme.secondary).accessibilityAddTraits(.isHeader)
            }
            if items.isEmpty {
                Text(empty).font(.islandBody).foregroundStyle(Theme.secondary).padding(.top, 4)
            } else {
                ScrollViewReader { proxy in
                    FadingScroll(bleeds: true) {
                        LazyVStack(spacing: 2) {
                            ForEach(items) { item in
                                row(item)
                            }
                        }
                    }
                    .arrowKeys(through: items.compactMap { $0.url == nil ? nil : $0.id }, focus: $focused)
                    .onChange(of: focused) { if let focused { proxy.scrollTo(focused) } }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .focusSection()
    }

    private func row(_ item: PullRequest) -> some View {
        let open: (() -> Void)? = item.url.map { url in
            { openURL(url) }
        }
        return PullRow(item: item, open: open)
            .focused($focused, equals: item.id)
    }
}

private struct PullRow: View {
    let item: PullRequest
    let open: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        if let open {
            Button(action: open) { label }
                .buttonStyle(BareButtonStyle())
                .onHover { hovering = $0 }
                .onKeyPress(.return) { open(); return .handled }
                .help(description)
                .accessibilityLabel(description)
        } else {
            label.spoken(description)
        }
    }

    private var label: some View {
        HStack(spacing: 6) {
            Image(systemName: checkSymbol)
                .font(.islandBody)
                .foregroundStyle(checkTint)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.islandBody).foregroundStyle(Theme.primary).lineLimit(1)
                HStack(spacing: 4) {
                    Text(item.repository).lineLimit(1).truncationMode(.middle)
                    Text(verbatim: "#\(item.number)").fixedSize()
                    Spacer(minLength: 0)
                    ForEach(badges, id: \.label) { badge in
                        HStack(spacing: 2) {
                            Image(systemName: badge.symbol)
                            if let count = badge.count {
                                Text(count, format: .number.notation(.compactName)).lineLimit(1)
                            }
                        }
                        .fixedSize()
                        .foregroundStyle(badge.tint)
                        .help(badge.label)
                    }
                }
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 34)
        .background(hovering ? Theme.raisedHover : Theme.raised, in: .rect(cornerRadius: 6))
        .contentShape([.interaction, .focusEffect], .rect(cornerRadius: 6))
    }

    private var description: String {
        ([item.title, "\(item.repository), pull request \(item.number)", checkLabel] + badges.map(\.label)).joined(separator: ", ")
    }

    private var checkSymbol: String {
        switch item.checks {
        case .passing: "checkmark.circle.fill"
        case .failing: "xmark.circle.fill"
        case .running: "clock"
        case .none: "minus.circle"
        case .hidden: "questionmark.circle"
        }
    }

    private var checkLabel: String {
        switch item.checks {
        case .passing: "Checks passing"
        case .failing: "Checks failing"
        case .running: "Checks running"
        case .none: "No checks"
        case .hidden: "Your token cannot read checks"
        }
    }

    private var checkTint: Color {
        switch item.checks {
        case .passing: Theme.green
        case .failing: Theme.red
        case .running: Theme.yellow
        case .none, .hidden: Theme.secondary
        }
    }

    private var badges: [(symbol: String, count: Int?, tint: Color, label: String)] {
        var result: [(String, Int?, Color, String)] = []
        if item.draft { result.append(("pencil.line", nil, Theme.secondary, "Draft")) }
        if item.conflicts { result.append(("exclamationmark.triangle", nil, Theme.red, "Merge conflicts")) }
        if item.approvals > 0 {
            result.append(("checkmark", item.approvals, Theme.green, item.approvals == 1 ? "1 approval" : "\(item.approvals) approvals"))
        }
        if item.changes > 0 {
            result.append(("arrow.uturn.backward", item.changes, Theme.yellow, item.changes == 1 ? "1 change requested" : "\(item.changes) changes requested"))
        }
        return result
    }
}
