import Foundation
import SwiftUI
import Testing
@testable import JPYKit

@Suite
struct PullsTests {
    @Test func searchesBothQueuesInOneRequestAndDecodesSignals() async throws {
        let transport = PullFixture(body: Self.success)
        let client = GitHubPulls(transport: transport)
        let (result, reset) = try await client.fetch(token: "fixture", scope: PullScope("Acme, Team/Jpy"), closed: nil)

        let review = try #require(result.reviews.first)
        let own = try #require(result.mine.first)
        #expect(review.checks == .running)
        #expect(review.approvals == 1)
        #expect(review.url?.host == "github.com")
        #expect(own.checks == .failing)
        #expect(own.changes == 1)
        #expect(own.conflicts && own.draft && own.bot)
        #expect(reset == nil)
        let requests = await transport.requests
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.url?.absoluteString == "https://api.github.com/graphql")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        let encoded = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let variables = try #require(body["variables"] as? [String: String])
        #expect(variables["reviewsQuery"] == "is:pr is:open review-requested:@me (org:acme OR user:acme OR repo:team/jpy)")
        #expect(variables["mineQuery"]?.contains("author:@me") == true)
        #expect((body["query"] as? String)?.contains("latestOpinionatedReviews") == true)
    }

    @Test func closedQueryReadsOnlyTheChosenQueue() async throws {
        let transport = PullFixture(body: Self.success)
        let (result, _) = try await GitHubPulls(transport: transport)
            .fetch(token: "fixture", scope: PullScope(""), closed: .reviews)
        #expect(result.reviews.count == 1 && result.mine.isEmpty)
        let requests = await transport.requests
        #expect(requests.count == 1)
        let body = String(decoding: try #require(requests.first?.httpBody), as: UTF8.self)
        #expect(!body.contains("author:@me"))
        #expect(!body.contains("statusCheckRollup"))
        #expect(!body.contains("latestOpinionatedReviews"))
    }

    @Test func followsCursorsAndDeduplicatesAcrossSearchPages() async throws {
        let first = Self.success.replacingOccurrences(of: #""issueCount": 1, "pageInfo": { "hasNextPage": false }"#,
                                                       with: #""issueCount": 2, "pageInfo": { "hasNextPage": true, "endCursor": "cursor" }"#)
        let transport = PullFixture(bodies: [first, Self.success])
        let (result, _) = try await GitHubPulls(transport: transport)
            .fetch(token: "fixture", scope: PullScope(""), closed: nil)
        #expect(result.reviews.count == 1 && result.mine.count == 1)
        let requests = await transport.requests
        #expect(requests.count == 2)
        let body = String(decoding: try #require(requests.last?.httpBody), as: UTF8.self)
        #expect(body.contains("cursor"))
    }

    @Test func distinguishesConnectionFailuresAndServerBackoff() async throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let cases: [(Int, [String: String], String, PullFailure)] = [
            (401, [:], "", .badToken),
            (403, [:], "", .missingRights),
            (403, [:], #"{"message":"You have exceeded a secondary rate limit."}"#, .rateLimited(now.addingTimeInterval(60))),
            (200, [:], #"{"errors":[{"type":"FORBIDDEN","message":"Resource not accessible"}]}"#, .missingRights),
            (429, ["Retry-After": "1800"], "", .rateLimited(now.addingTimeInterval(1800))),
            (200, ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "9000"],
             #"{"errors":[{"type":"RATE_LIMITED","message":"Rate limit exceeded"}]}"#, .rateLimited(Date(timeIntervalSince1970: 9_000))),
            (503, [:], "", .unavailable),
        ]
        for (status, headers, body, expected) in cases {
            let client = GitHubPulls(transport: PullFixture(body: body, status: status, headers: headers))
            await #expect(throws: expected) {
                try await client.fetch(token: "fixture", scope: PullScope(""), closed: nil, now: now)
            }
        }
        let client = GitHubPulls(transport: PullFixture(error: URLError(.notConnectedToInternet)))
        await #expect(throws: PullFailure.offline) {
            try await client.fetch(token: "fixture", scope: PullScope(""), closed: nil, now: now)
        }
    }

    @Test func aTokenThatCannotReadChecksStillShowsPullRequests() async throws {
        let refused = Self.success
            .replacingOccurrences(of: #""statusCheckRollup": { "state": "PENDING" }"#, with: #""statusCheckRollup": null"#)
            .replacingOccurrences(of: #""data": {"#, with: """
                "errors": [{ "type": "FORBIDDEN", "path": ["reviews", "nodes", 0, "statusCheckRollup"],
                             "message": "Resource not accessible by personal access token" }],
                "data": {
                """)
        let (result, _) = try await GitHubPulls(transport: PullFixture(body: refused))
            .fetch(token: "fixture", scope: PullScope(""), closed: nil)
        #expect(result.reviews.first?.checks == .hidden)
        #expect(result.mine.first?.checks == .failing)

        let other = refused.replacingOccurrences(of: #"0, "statusCheckRollup"]"#, with: #"0, "mergeable"]"#)
        await #expect(throws: PullFailure.missingRights) {
            try await GitHubPulls(transport: PullFixture(body: other)).fetch(token: "fixture", scope: PullScope(""), closed: nil)
        }
    }

    @Test @MainActor func oldSettingsAndLiveFiltersDriveTheTileAndCompact() throws {
        let preferences = Preferences(defaults: nil)
        preferences.values = Preferences.decode(Data(#"{"pullsRepositories":["studio/jpy"],"pullsOptions":{"hideDrafts":true}}"#.utf8))
        let connections = Connections(store: MemorySecretStore(), defaults: nil)
        let model = PullsModel(connections: connections, preferences: preferences, transport: PullFixture(body: Self.success))
        model.loadDemo()
        #expect(model.scopeText == "studio/jpy")
        #expect(preferences.values.pullsOptions.hideBots)
        #expect(model.lists.mine.count == 1)
        #expect(model.compact?.text == "2")

        preferences.values.compactOrder = [.pulls]
        #expect(model.compact?.text == "2")
        preferences.values.pullsOptions.closed = .failures
        #expect(model.compact?.leading == "Checks")
        #expect(model.compact?.text == "1")
        preferences.values.pullsOptions.order = .oldest
        #expect(model.lists.reviews.map(\.number) == [72, 84])
        preferences.values.pullsOptions.scope = "other/frontend"
        #expect(model.lists.reviews.isEmpty && model.lists.mine.isEmpty)
        #expect(model.compact == nil)
        #expect(!PullScope("team/repo is:closed").isValid)
    }

    /// Nothing reaches GitHub while offline, so there is nobody to spare. After a flight the list has to come back by itself.
    @Test func offlineIsTriedAgainEveryMinute() {
        #expect([1, 2, 7].map { PullsModel.pause(after: .offline, count: $0) } == [60, 60, 60])
        #expect([1, 2, 7].map { PullsModel.pause(after: .unavailable, count: $0) } == [60, 120, 3840])
    }

    @Test func finishedChecksAreSaidOnce() {
        var notices = CheckNotices()
        #expect(notices.next([PullLists.sample(1, "", .passing), PullLists.sample(2, "", .running), PullLists.sample(3, "", .running)]) == nil && notices.isWaiting)
        let one = notices.next([PullLists.sample(1, "", .failing), PullLists.sample(2, "", .passing), PullLists.sample(3, "", .running)])
        #expect([one?.leading, one?.text] == ["#2", "Checks passed"])
        #expect(notices.next([PullLists.sample(2, "", .passing), PullLists.sample(3, "", .running)]) == nil)
        // A new push takes the checks away for a moment.
        #expect(notices.next([PullLists.sample(3, "", .none)]) == nil && !notices.isWaiting)
        _ = notices.next([PullLists.sample(1, "", .running), PullLists.sample(2, "", .running), PullLists.sample(3, "", .running)])
        let several = notices.next([PullLists.sample(1, "", .passing), PullLists.sample(2, "", .failing), PullLists.sample(3, "", .failing)])
        #expect([several?.leading, several?.text] == ["Checks", "2 failed"])
    }

    @Test func noticesNeedTheOwnPullRequestsToo() async throws {
        let transport = PullFixture(body: Self.success)
        let (lists, _) = try await GitHubPulls(transport: transport).fetch(token: "fixture", scope: PullScope(""), closed: .reviews, checks: true)
        #expect(!lists.mine.isEmpty)
    }

    @Test @MainActor func describesWorkingStatesAndTheSetupAction() {
        let services = Screen.demoServices()
        let size = CGSize(width: Theme.fullWidth, height: Theme.contentHeight)
        let working = AccessibilityTree.read(PullsView(model: services.pulls, state: services.state, size: .full), size: size)
        #expect(working.contains { $0.label == "Waiting for your review" && $0.value == "2" })
        #expect(working.contains { $0.label.contains("Checks failing") && $0.label.contains("Merge conflicts") })
        #expect(working.contains { $0.label.contains("2 approvals") })

        let empty = PullsModel(connections: Connections(store: MemorySecretStore(), defaults: nil), preferences: Preferences(defaults: nil))
        let setup = AccessibilityTree.read(PullsView(model: empty, state: services.state, size: .half),
                                           size: CGSize(width: Theme.halfWidth, height: Theme.contentHeight))
        #expect(setup.filter { $0.role == "AXButton" }.map(\.label) == ["Connect GitHub"])
    }

    @Test @MainActor func hidesAndCancelsANetworkRequestWithNoClosedOptIn() async throws {
        let preferences = Preferences(defaults: nil)
        let connections = Connections(store: MemorySecretStore(), defaults: nil)
        let transport = WaitingPullFixture()
        let model = PullsModel(connections: connections, preferences: preferences, transport: transport)
        defer { model.stop() }

        model.start()
        #expect(model.status == .noToken)
        try connections.connect(.github, token: "fixture")
        model.setVisible(true)
        try await eventually("network request began") { transport.started == 1 }
        model.setVisible(false)
        try await eventually("hidden request was cancelled") { transport.cancelled == 1 }
        #expect(model.compact == nil)
    }

    @Test @MainActor func closedOptOutCancelsEvenWhenTheComponentStaysOnAPage() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.pages = [Page(left: .pulls, right: nil)]
        preferences.values.compactOrder = [.pulls]
        let connections = Connections(store: MemorySecretStore(), defaults: nil)
        try connections.connect(.github, token: "fixture")
        let transport = WaitingPullFixture()
        let model = PullsModel(connections: connections, preferences: preferences, transport: transport)
        defer { model.stop() }

        model.start()
        try await eventually("closed request began") { transport.started == 1 }
        preferences.values.compactOrder = []
        try await eventually("closed request was cancelled") { transport.cancelled == 1 }
        #expect(model.compact == nil)
    }

    private static let success = """
        {
          "data": {
            "viewer": { "login": "developer" },
            "reviews": {
              "issueCount": 1, "pageInfo": { "hasNextPage": false },
              "nodes": [{
                "id": "a", "number": 42, "title": "Improve preview clarity",
                "repository": { "nameWithOwner": "team/jpy" }, "url": "https://github.com/team/jpy/pull/42",
                "isDraft": false, "createdAt": "2026-01-02T00:00:00Z", "updatedAt": "2026-01-03T00:00:00Z",
                "author": { "login": "author", "__typename": "User" }, "mergeable": "MERGEABLE",
                "statusCheckRollup": { "state": "PENDING" },
                "latestOpinionatedReviews": { "nodes": [{ "state": "APPROVED" }, { "state": "COMMENTED" }] }
              }]
            },
            "mine": {
              "issueCount": 1, "pageInfo": { "hasNextPage": false },
              "nodes": [{
                "id": "b", "number": 49, "title": "Update a dependency",
                "repository": { "nameWithOwner": "team/jpy" }, "url": "https://github.com/team/jpy/pull/49",
                "isDraft": true, "createdAt": "2026-01-04T00:00:00Z", "updatedAt": "2026-01-05T00:00:00Z",
                "author": { "login": "automation[bot]", "__typename": "Bot" }, "mergeable": "CONFLICTING",
                "statusCheckRollup": { "state": "ERROR" },
                "latestOpinionatedReviews": { "nodes": [{ "state": "CHANGES_REQUESTED" }] }
              }]
            }
          }
        }
        """
}

private actor PullFixture: TaskTransport {
    private let bodies: [String]
    private let status: Int
    private let headers: [String: String]
    private let error: URLError?
    private(set) var requests: [URLRequest] = []

    init(bodies: [String]) {
        self.bodies = bodies
        status = 200
        headers = [:]
        error = nil
    }

    init(body: String = "", status: Int = 200, headers: [String: String] = [:], error: URLError? = nil) {
        bodies = [body]
        self.status = status
        self.headers = headers
        self.error = error
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let index = min(requests.count, bodies.count - 1)
        requests.append(request)
        if let error { throw error }
        return (Data(bodies[index].utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
}

@MainActor
private final class WaitingPullFixture: TaskTransport {
    private(set) var started = 0
    private(set) var cancelled = 0

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        started += 1
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        for await _ in stream {}
        continuation.finish()
        cancelled += 1
        throw CancellationError()
    }
}
