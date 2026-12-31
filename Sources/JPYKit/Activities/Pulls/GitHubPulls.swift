import Foundation

extension ConnectorID {
    static let github = ConnectorID(
        rawValue: "github", title: "GitHub", symbol: "arrow.triangle.pull", summary: "Pull requests, reviews and checks.",
        method: .token(page: URL(string: "https://github.com/settings/personal-access-tokens/new")!,
                       hint: "Give it read access to Pull requests. A fine-grained token covers one owner and cannot read checks, so those show a question mark. A classic token with the repo scope reads them too, but may also change your repositories."),
        component: .pulls)
}

enum PullFailure: Error, Equatable {
    case badToken, missingRights, offline, rateLimited(Date), unavailable
    /// The tool whose login is used did not hand one out.
    case cli(GitHubCLI.Failure)

    /// It stays like this until somebody does something about it.
    var needsLogin: Bool {
        switch self {
        // The tool can be slow right after a login. The next try finds it ready.
        case .cli(.noAnswer), .offline, .rateLimited, .unavailable: false
        case .badToken, .missingRights, .cli: true
        }
    }
}

struct GitHubPulls: Sendable {
    enum Queue: String, CaseIterable {
        case reviews, mine
        var qualifier: String { self == .reviews ? "review-requested:@me" : "author:@me" }
    }

    let transport: any TaskTransport

    func fetch(token: String, scope: PullScope, closed: PullsOptions.Closed?, checks: Bool = false,
               now: Date? = nil) async throws -> (PullLists, Date?) {
        guard scope.isValid else { throw PullFailure.unavailable }
        let queues: [Queue] = switch closed {
        case .reviews: checks ? Queue.allCases : [.reviews]
        case .failures: [.mine]
        case nil: Queue.allCases
        }
        let detail = closed == nil
        var cursors = Dictionary(uniqueKeysWithValues: queues.map { ($0, "") })
        var results = PullLists()
        var remainingReset: Date?
        // GitHub search only exposes the first 1,000 matches.
        for page in 0..<20 {
            try Task.checkCancellation()
            let requested = queues.filter { cursors[$0] != nil }
            let response = try await send(token: token, queries: requested.map { queue in
                (queue, "is:pr is:open \(queue.qualifier)" + scope.search,
                 cursors[queue] ?? "")
            }, repositories: page == 0 && detail ? scope.names.filter { $0.contains("/") } : [], detail: detail,
                                          includeChecks: checks || closed != .reviews, now: now)
            for queue in requested {
                guard let result = response.data[queue.rawValue] else { throw PullFailure.unavailable }
                let items = result.nodes.compactMap { $0?.item(readsChecks: response.readsChecks) }
                let more = result.pageInfo.hasNextPage
                let next = more ? result.pageInfo.endCursor : nil
                cursors[queue] = next == cursors[queue] ? nil : next
                switch queue {
                case .reviews:
                    results.reviews = Self.appendingUnique(items, to: results.reviews)
                    results.moreReviews = more || result.issueCount > results.reviews.count
                case .mine:
                    results.mine = Self.appendingUnique(items, to: results.mine)
                    results.moreMine = more || result.issueCount > results.mine.count
                }
            }
            remainingReset = response.reset
            if cursors.isEmpty || remainingReset != nil { break }
        }
        return (results, remainingReset)
    }

    private static func appendingUnique(_ items: [PullRequest], to existing: [PullRequest]) -> [PullRequest] {
        var known = Set(existing.map(\.id))
        return existing + items.filter { known.insert($0.id).inserted }
    }

    private func send(token: String, queries: [(Queue, String, String)], repositories: [String],
                      detail: Bool, includeChecks: Bool, now: Date?) async throws -> (data: [String: SearchPage], reset: Date?, readsChecks: Bool) {
        var fields = ["viewer { login }"]
        var declarations: [String] = []
        var variables: [String: String] = [:]
        let checks = includeChecks ? "statusCheckRollup { state }" : ""
        let details = detail ? "title url mergeable latestOpinionatedReviews(first: 50) { nodes { state } }" : ""
        for (queue, search, cursor) in queries {
            let query = queue.rawValue + "Query"
            let after = queue.rawValue + "After"
            declarations += ["$\(query): String!", "$\(after): String"]
            variables[query] = search
            if !cursor.isEmpty { variables[after] = cursor }
            fields.append("""
                \(queue.rawValue): search(query: $\(query), type: ISSUE, first: 50, after: $\(after)) {
                  issueCount pageInfo { hasNextPage endCursor }
                  nodes { ... on PullRequest {
                    id number isDraft createdAt updatedAt author { login __typename }
                    repository { nameWithOwner } \(checks) \(details)
                  } }
                }
                """)
        }
        for (index, repository) in repositories.enumerated() {
            let parts = repository.split(separator: "/")
            let owner = "owner\(index)"
            let name = "name\(index)"
            declarations += ["$\(owner): String!", "$\(name): String!"]
            variables[owner] = String(parts[0])
            variables[name] = String(parts[1])
            fields.append("repo\(index): repository(owner: $\(owner), name: $\(name)) { pullRequests(first: 1) { totalCount } }")
        }

        let client = TaskClient(host: "api.github.com", authorization: "Bearer \(token)", transport: transport)
        let question = try JSONEncoder().encode(RequestBody(
            query: "query(\(declarations.joined(separator: ", "))) { \(fields.joined(separator: "\n")) }",
            variables: variables))

        let (body, response): (Data, HTTPURLResponse)
        do {
            (body, response) = try await client.answer("/graphql", body: question, method: "POST")
        } catch let error as URLError where error.code != .cancelled {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed:
                throw PullFailure.offline
            default: throw PullFailure.unavailable
            }
        }
        try Task.checkCancellation()
        let receivedAt = now ?? Date()

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let envelope = try? decoder.decode(ResponseBody.self, from: body)
        let errors = envelope?.errors ?? []
        let isLimited = response.statusCode == 429 || errors.contains(where: \.isRateLimit)
            || envelope?.message?.localizedCaseInsensitiveContains("rate limit") == true
            || (response.statusCode == 403 && (response.value(forHTTPHeaderField: "Retry-After") != nil
                || response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0"))
        let reset = Self.rateReset(response, now: receivedAt)
        if isLimited { throw PullFailure.rateLimited(reset ?? receivedAt.addingTimeInterval(60)) }

        if response.statusCode == 401 { throw PullFailure.badToken }
        // A fine-grained token may read pull requests but not their checks. GitHub then answers with everything else.
        let blocking = envelope?.data?.viewer == nil ? errors : errors.filter { !$0.hidesOnlyChecks }
        if response.statusCode == 403 || blocking.contains(where: \.isPermissionError) { throw PullFailure.missingRights }
        guard (200..<300).contains(response.statusCode), blocking.isEmpty, let data = envelope?.data, data.viewer != nil else {
            throw PullFailure.unavailable
        }
        return (try data.queues(requested: queries.map { $0.0.rawValue }), reset, blocking.count == errors.count)
    }

    static func rateReset(_ response: HTTPURLResponse, now: Date) -> Date? {
        var dates: [Date] = []
        // GitHub means an hour at most. A wait without end is too long to sleep.
        let longest: TimeInterval = 86_400
        if let header = response.value(forHTTPHeaderField: "Retry-After") { dates.append(RetryAfter.date(header, now: now, longest: longest)) }
        if response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0",
           let epoch = response.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init), epoch.isFinite {
            dates.append(Date(timeIntervalSince1970: epoch))
        }
        return dates.max().map { min(max($0, now.addingTimeInterval(1)), now.addingTimeInterval(longest)) }
    }
}

private struct RequestBody: Encodable {
    let query: String
    let variables: [String: String]
}

private struct ResponseBody: Decodable {
    struct Problem: Decodable {
        /// A field name, or nothing for a position in a list.
        struct Step: Decodable {
            let name: String?
            init(from decoder: any Decoder) throws { name = try? decoder.singleValueContainer().decode(String.self) }
        }

        let type: String?
        let message: String
        let path: [Step]?

        var hidesOnlyChecks: Bool { isPermissionError && path?.contains { $0.name == "statusCheckRollup" } == true }

        var isRateLimit: Bool {
            type == "RATE_LIMITED" || message.localizedCaseInsensitiveContains("rate limit")
        }

        var isPermissionError: Bool {
            ["FORBIDDEN", "NOT_FOUND", "INSUFFICIENT_SCOPES", "UNAUTHORIZED"].contains(type ?? "")
                || message.localizedCaseInsensitiveContains("resource not accessible")
                || message.localizedCaseInsensitiveContains("scopes")
        }
    }

    struct Payload: Decodable {
        struct Viewer: Decodable { let login: String }
        let viewer: Viewer?
        let reviews: SearchPage?
        let mine: SearchPage?

        func queues(requested: [String]) throws -> [String: SearchPage] {
            let all = ["reviews": reviews, "mine": mine].compactMapValues { $0 }
            guard requested.allSatisfy({ all[$0] != nil }) else { throw PullFailure.unavailable }
            return all
        }
    }

    let data: Payload?
    let errors: [Problem]?
    let message: String?
}

private struct SearchPage: Decodable {
    struct PageInfo: Decodable {
        let hasNextPage: Bool
        let endCursor: String?
    }
    let issueCount: Int
    let pageInfo: PageInfo
    let nodes: [Node?]
}

private struct Node: Decodable {
    struct Author: Decodable {
        let login: String
        let __typename: String
    }
    struct Repository: Decodable { let nameWithOwner: String }
    struct Rollup: Decodable { let state: String }
    struct Reviews: Decodable {
        struct Review: Decodable { let state: String }
        let nodes: [Review?]
    }

    let id: String?
    let number: Int?
    let title: String?
    let repository: Repository?
    let url: URL?
    let statusCheckRollup: Rollup?
    let latestOpinionatedReviews: Reviews?
    let isDraft: Bool?
    let mergeable: String?
    let author: Author?
    let createdAt: Date?
    let updatedAt: Date?

    func item(readsChecks: Bool) -> PullRequest? {
        guard let id, let number, let repository, let isDraft, let createdAt, let updatedAt else { return nil }
        let checks: PullRequest.Checks = switch statusCheckRollup?.state {
        case "SUCCESS": .passing
        case "FAILURE", "ERROR": .failing
        case "PENDING", "EXPECTED": .running
        default: readsChecks ? .none : .hidden
        }
        let states = latestOpinionatedReviews?.nodes.compactMap { $0?.state } ?? []
        let target = url.flatMap { $0.scheme == "https" && $0.host == "github.com" ? $0 : nil }
        let bot = author?.__typename == "Bot" || author?.login.lowercased().hasSuffix("[bot]") == true
        return PullRequest(id: id, number: number, title: title ?? "", repository: repository.nameWithOwner, url: target,
                           checks: checks, approvals: states.filter { $0 == "APPROVED" }.count,
                           changes: states.filter { $0 == "CHANGES_REQUESTED" }.count,
                           draft: isDraft, conflicts: mergeable == "CONFLICTING", bot: bot, created: createdAt, updated: updatedAt)
    }
}
