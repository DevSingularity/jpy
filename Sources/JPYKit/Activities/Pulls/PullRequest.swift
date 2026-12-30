import Foundation

struct PullRequest: Identifiable, Equatable, Sendable {
    enum Checks: String, Sendable {
        case passing, failing, running, none, hidden
    }

    let id: String
    let number: Int
    let title: String
    let repository: String
    let url: URL?
    let checks: Checks
    let approvals: Int
    let changes: Int
    let draft: Bool
    let conflicts: Bool
    let bot: Bool
    let created: Date
    let updated: Date

    var needsAttention: Bool { checks == .failing || changes > 0 || conflicts }
}

struct PullLists: Equatable, Sendable {
    var reviews: [PullRequest] = []
    var mine: [PullRequest] = []
    var moreReviews = false
    var moreMine = false

    func filtered(_ options: PullsOptions, scope: PullScope) -> Self {
        func display(_ items: [PullRequest]) -> [PullRequest] {
            items.filter { options.includes($0, in: scope) }.sorted { lhs, rhs in
                if options.order == .attention, lhs.needsAttention != rhs.needsAttention { return lhs.needsAttention }
                if options.order == .oldest, lhs.created != rhs.created { return lhs.created < rhs.created }
                if lhs.updated != rhs.updated { return lhs.updated > rhs.updated }
                return lhs.id < rhs.id
            }
        }
        return Self(reviews: display(reviews), mine: display(mine), moreReviews: moreReviews, moreMine: moreMine)
    }

    static let demo = PullLists(
        reviews: [
            sample(84, "Tighten the shortcuts panel", .passing, approvals: 2),
            sample(72, "Update the release checklist", .running),
        ],
        mine: [
            sample(90, "Keep filters between visits", .failing, changes: 1, conflicts: true),
            sample(88, "Sketch the command palette", .none, draft: true),
        ]
    )

    static func sample(_ number: Int, _ title: String, _ checks: PullRequest.Checks,
                       approvals: Int = 0, changes: Int = 0, draft: Bool = false, conflicts: Bool = false) -> PullRequest {
        PullRequest(id: "\(number)", number: number, title: title, repository: "studio/jpy", url: nil,
                    checks: checks, approvals: approvals, changes: changes, draft: draft, conflicts: conflicts,
                    bot: false, created: Date(timeIntervalSince1970: Double(number)), updated: Date(timeIntervalSince1970: Double(number)))
    }
}

extension PullsOptions {
    func includes(_ item: PullRequest, in scope: PullScope) -> Bool {
        guard scope.isValid, !(hideDrafts && item.draft), !(hideBots && item.bot) else { return false }
        let repository = item.repository.lowercased()
        return scope.names.isEmpty || scope.names.contains { repository == $0 || repository.hasPrefix($0 + "/") }
    }
}
