import SwiftUI

struct PullsView: View {
    let model: PullsModel
    let state: NotchState
    let size: ActivitySize
    @State private var tab: Tab?
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Tab { case reviews, mine }

    var body: some View {
        Tile {
            switch model.status {
            case .ready:
                let lists = model.lists
                if !model.fullLoaded {
                    loading
                } else if lists.reviews.isEmpty && lists.mine.isEmpty && !lists.moreReviews && !lists.moreMine {
                    Notice(symbol: "checkmark.circle", title: "All clear", message: "No open pull requests match your filters.")
                } else {
                    dashboard(lists)
                }
            case .loading:
                loading
            case .noToken:
                Notice(symbol: ActivityID.pulls.symbol, title: "Connect GitHub", message: "Add a GitHub token in Settings under Connections.")
            case .invalidScope:
                Notice(symbol: "line.3.horizontal.decrease.circle", title: "Check repository names",
                       message: "Use an owner or an owner/repository name in Settings.")
            case .failed(let failure):
                failureNotice(failure)
            }
        }
    }

    private var loading: some View {
        Notice(symbol: ActivityID.pulls.symbol, title: "Checking GitHub", message: "Looking for reviews and open pull requests.")
    }

    private func dashboard(_ lists: PullLists) -> some View {
        let selected = Binding {
            tab ?? (lists.reviews.isEmpty ? Tab.mine : .reviews)
        } set: { tab = $0 }
        return content(lists, selected: selected)
    }

    private func content(_ lists: PullLists, selected: Binding<Tab>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text("\(lists.reviews.count)\(lists.moreReviews ? "+" : "")")
                    .font(.islandHero)
                    .foregroundStyle(ActivityID.pulls.tint)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : Theme.content, value: lists.reviews.count)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .accessibilityHidden(true)
                Text("Waiting for your review")
                    .font(.islandTitle)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                    .accessibilityLabel("\(lists.reviews.count)\(lists.moreReviews ? " or more" : "") reviews waiting for you")
                Spacer(minLength: 0)
                if size == .half {
                    Segments(options: [(.reviews, "Review"), (.mine, "Mine")], selection: selected, tint: ActivityID.pulls.tint)
                }
            }
            .frame(height: 40)
            if size == .full {
                HStack(alignment: .top, spacing: 14) {
                    list(lists.reviews, empty: "No reviews waiting", heading: "For review")
                    list(lists.mine, empty: "No open pull requests", heading: "Mine")
                }
            } else {
                list(selected.wrappedValue == .reviews ? lists.reviews : lists.mine,
                     empty: selected.wrappedValue == .reviews ? "No reviews waiting" : "No open pull requests")
            }
        }
    }

    private func list(_ items: [PullRequest], empty: String, heading: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let heading {
                Text(heading).font(.islandCaption).foregroundStyle(Theme.secondary)
            }
            if items.isEmpty {
                Text(empty).font(.islandBody).foregroundStyle(Theme.secondary).padding(.top, 5)
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(items) { item in
                            PullRow(item: item) {
                                if let url = item.url { openURL(url) }
                            }
                        }
                    }
                }
                .defaultScrollAnchor(.top)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func failureNotice(_ failure: PullFailure) -> some View {
        switch failure {
        case .badToken:
            Notice(symbol: "key", title: "GitHub token rejected", message: "Replace the token in Settings under Connections.")
        case .missingRights:
            Notice(symbol: "lock", title: "GitHub access needed",
                   message: "Check that the token can read the selected repositories, pull requests and checks.")
        case .offline:
            Notice(symbol: "wifi.slash", title: "You’re offline",
                   message: "Reviews will refresh when GitHub is reachable.")
        case .rateLimited(let until):
            Notice(symbol: "clock", title: "GitHub rate limit",
                   message: "Next retry after \(until.formatted(date: .omitted, time: .shortened)).")
        case .unavailable:
            Notice(symbol: "exclamationmark.circle", title: "GitHub is unavailable", message: "Reviews will refresh automatically.")
        }
    }
}

private struct PullRow: View {
    let item: PullRequest
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Image(systemName: checkSymbol)
                    .font(.islandBody)
                    .foregroundStyle(checkTint)
                    .frame(width: 13)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.islandBody).foregroundStyle(Theme.primary).lineLimit(1)
                    Text("\(item.repository) #\(item.number)").font(.islandCaption)
                        .foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                ForEach(badges, id: \.label) { badge in
                    HStack(spacing: 2) {
                        Image(systemName: badge.symbol)
                        if let count = badge.count { Text(count, format: .number.notation(.compactName)).lineLimit(1) }
                    }
                    .font(.islandCaption)
                    .foregroundStyle(badge.tint)
                    .help(badge.label)
                }
            }
            .padding(.horizontal, 5)
            .frame(height: 30)
            .background(hovering ? Theme.raisedHover : Theme.raised, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(([item.title, checkLabel] + badges.map(\.label)).joined(separator: " · "))
        .accessibilityLabel(([item.title, item.repository, checkLabel] + badges.map(\.label)).joined(separator: ", "))
    }

    private var checkSymbol: String {
        switch item.checks {
        case .passing: "checkmark.circle.fill"
        case .failing: "xmark.circle.fill"
        case .running: "clock"
        case .none: "minus.circle"
        }
    }

    private var checkLabel: String {
        switch item.checks {
        case .passing: "Checks passing"
        case .failing: "Checks failing"
        case .running: "Checks running"
        case .none: "No checks"
        }
    }

    private var checkTint: Color {
        switch item.checks {
        case .passing: Theme.green
        case .failing: Theme.red
        case .running: Theme.yellow
        case .none: Theme.secondary
        }
    }

    private var badges: [(symbol: String, count: Int?, tint: Color, label: String)] {
        var result: [(String, Int?, Color, String)] = []
        if item.draft { result.append(("pencil.line", nil, Theme.secondary, "Draft")) }
        if item.conflicts { result.append(("exclamationmark.triangle", nil, Theme.red, "Merge conflicts")) }
        if item.approvals > 0 { result.append(("checkmark", item.approvals, Theme.green, "\(item.approvals) approvals")) }
        if item.changes > 0 { result.append(("arrow.uturn.backward", item.changes, Theme.yellow, "\(item.changes) changes requested")) }
        return result
    }
}
