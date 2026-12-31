import SwiftUI

struct PullsView: View {
    let model: PullsModel
    let state: NotchState
    let size: ActivitySize
    @State private var tab: Tab?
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
                } else if size == .full {
                    wide(lists)
                } else {
                    half(lists)
                }
            case .loading:
                loading
            case .noToken:
                connectionNotice("See what waits for you", "Reviews, checks and your open pull requests.", action: "Connect GitHub")
            case .invalidScope:
                Notice(symbol: "line.3.horizontal.decrease.circle", title: "Check repository names",
                       message: "Use an owner or an owner/repository name in Settings.")
            case .failed(let failure):
                failureNotice(failure)
            }
        }
    }

    private var loading: some View {
        Notice(symbol: ActivityID.pulls.symbol, title: "Loading pull requests")
    }

    private func wide(_ lists: PullLists) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Spacer(minLength: 0)
                count(lists)
                Text("Waiting for\nyour review")
                    .font(.islandTitle)
                    .foregroundStyle(Theme.secondary)
                    .accessibilityHidden(true)
            }
            .frame(width: 112, alignment: .leading)
            PullList(items: lists.reviews, heading: "For review", empty: "No reviews waiting")
            PullList(items: lists.mine, heading: "Mine", empty: "No open pull requests")
        }
    }

    private func half(_ lists: PullLists) -> some View {
        let selection = Binding<Tab> {
            tab ?? (lists.reviews.isEmpty && !lists.moreReviews ? .mine : .reviews)
        } set: { tab = $0 }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                count(lists)
                Text("Waiting for\nyour review")
                    .font(.islandBody)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Segments(options: [(.reviews, "Review"), (.mine, "Mine")], selection: selection, tint: ActivityID.pulls.tint)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(height: 42)
            PullList(items: selection.wrappedValue == .reviews ? lists.reviews : lists.mine,
                     empty: selection.wrappedValue == .reviews ? "No reviews waiting" : "No open pull requests")
        }
    }

    private func count(_ lists: PullLists) -> some View {
        let count = lists.reviews.count
        let number = count >= 1_000 ? count.formatted(.number.notation(.compactName)) : String(count)
        return Text(verbatim: number + (lists.moreReviews ? "+" : ""))
            .font(size == .full ? .islandDisplay : .islandHero)
            .foregroundStyle(ActivityID.pulls.tint)
            .opticalMargin(number, size: size == .full ? 56 : 38)
            .lineLimit(1)
            .minimumScaleFactor(0.58)
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : Theme.content, value: count)
            .spoken("Waiting for your review", value: "\(count)\(lists.moreReviews ? " or more" : "")")
    }

    private func connectionNotice(_ title: String, _ message: String, action: String) -> Notice {
        Notice(symbol: ActivityID.pulls.symbol, title: title, message: message,
               actionTitle: action, action: model.openConnections)
    }

    private func loginNotice(_ message: String) -> Notice {
        Notice(symbol: "exclamationmark.circle", title: "Could not sign in to GitHub", message: message, actionTitle: "Try again", action: model.retry)
    }

    private func failureNotice(_ failure: PullFailure) -> Notice {
        switch failure {
        case .cli(.notInstalled):
            connectionNotice("Could not sign in to GitHub", GitHubCLI.Failure.notInstalled.text, action: "Open Connections")
        case .cli(let failure):
            loginNotice(failure.text)
        case .badToken where model.usesCLI:
            loginNotice("Your GitHub CLI login is over. Run gh auth login in Terminal.")
        case .missingRights where model.usesCLI:
            connectionNotice("GitHub access needed", "Your GitHub CLI login cannot read pull requests in those repositories.", action: "Open Connections")
        case .badToken:
            connectionNotice("Could not sign in to GitHub", "Replace your GitHub token in Connections.", action: "Open Connections")
        case .missingRights:
            connectionNotice("GitHub access needed", "Check that your token can read pull requests in those repositories.", action: "Open Connections")
        case .offline:
            Notice(symbol: "wifi.slash", title: "Could not reach GitHub",
                   message: "Reviews will refresh when GitHub is reachable.")
        case .rateLimited(let until):
            Notice(symbol: "clock", title: "GitHub rate limit",
                   message: "Next refresh after \(until.formatted(date: .omitted, time: .shortened)).")
        case .unavailable:
            Notice(symbol: "exclamationmark.circle", title: "Could not load pull requests", message: "Reviews will refresh automatically.")
        }
    }
}
