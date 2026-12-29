import Foundation

struct LinearSource: TaskSource {
    let id = ConnectorID.linear
    private let client: TaskClient
    private static let pageLimit = 5

    /// Personal API keys go in the header as they are, without "Bearer".
    init(token: String, transport: any TaskTransport) {
        client = TaskClient(host: "api.linear.app", authorization: token, transport: transport)
    }

    /// Many issues never get a due date, so work in progress counts as today's too.
    func today(now: Date, calendar: Calendar) async throws -> TaskList {
        let filter = Filter(or: [.init(dueDate: .init(lte: Stamp.day(now, calendar))), .init(state: .init(type: .init(eq: "started")))],
                            state: .init(type: .init(nin: ["completed", "canceled", "duplicate"])))
        var list = TaskList(items: [], destinations: [])
        var seen: Set<String> = []
        var cursor: String?
        for page in 0..<Self.pageLimit {
            let viewer = try await run(Self.listQuery, ListVariables(filter: filter, after: cursor), as: ViewerData.self).viewer
            if page == 0 {
                list.destinations = viewer.teams.nodes.map {
                    TaskDestination(source: .linear, team: .init(id: $0.id, name: $0.name, assignee: viewer.id))
                }
            }
            list.items += viewer.assignedIssues.nodes.filter { seen.insert($0.id).inserted }.map { $0.item(calendar) }
            cursor = viewer.assignedIssues.pageInfo.endCursor
            guard viewer.assignedIssues.pageInfo.hasNextPage, cursor != nil else { break }
        }
        return list
    }

    func complete(_ item: TaskItem) async throws { try await move(item, to: item.workflow?.done) }
    func undoComplete(_ item: TaskItem) async throws { try await move(item, to: item.workflow?.open) }

    private func move(_ item: TaskItem, to state: String?) async throws {
        guard let state else { throw TaskFailure.unreadable }
        let query = "mutation($id: String!, $state: String!) { change: issueUpdate(id: $id, input: { stateId: $state }) { success } }"
        try await change(query, ["id": item.key, "state": state])
    }

    func add(_ draft: TaskDraft, to destination: TaskDestination, calendar: Calendar) async throws {
        guard let team = destination.team else { throw TaskFailure.unreadable }
        let query = """
        mutation($title: String!, $team: String!, $assignee: String!, $due: TimelessDate) {
          change: issueCreate(input: { title: $title, teamId: $team, assigneeId: $assignee, dueDate: $due }) { success }
        }
        """
        var variables = ["title": draft.title, "team": team.id, "assignee": team.assignee]
        if let due = draft.due { variables["due"] = Stamp.day(due.date, calendar) }
        try await change(query, variables)
    }

    private func change(_ query: String, _ variables: [String: String]) async throws {
        guard try await run(query, variables, as: ChangeData.self).change.success else { throw TaskFailure.unreadable }
    }

    private func run<Variables: Encodable, Answer: Decodable>(_ query: String, _ variables: Variables, as: Answer.Type) async throws -> Answer {
        let body = try JSONEncoder().encode(Question(query: query, variables: variables))
        let data = try await client.send("/graphql", body: body, method: "POST")
        // GraphQL reports most errors inside a normal answer.
        if let error = try JSONDecoder().decode(Problems.self, from: data).errors?.first { throw error.failure }
        guard let answer = try JSONDecoder().decode(Envelope<Answer>.self, from: data).data else { throw TaskFailure.unreadable }
        return answer
    }

    private static let listQuery = """
    query($filter: IssueFilter, $after: String) {
      viewer {
        id
        teams(first: 50) { nodes { id name } }
        assignedIssues(first: 50, after: $after, filter: $filter) {
          nodes {
            id identifier title url dueDate priority
            state { id }
            team { states(first: 5, filter: { type: { eq: "completed" } }) { nodes { id position } } }
          }
          pageInfo { hasNextPage endCursor }
        }
      }
    }
    """
}

// MARK: Wire format

private struct Question<Variables: Encodable>: Encodable {
    var query: String
    var variables: Variables
}

private struct ListVariables: Encodable {
    var filter: Filter
    var after: String?
}

private struct Filter: Encodable {
    struct Text: Encodable {
        var eq: String?
        var nin: [String]?
    }
    struct State: Encodable { var type: Text }
    struct Day: Encodable { var lte: String }
    struct Choice: Encodable {
        var dueDate: Day?
        var state: State?
    }
    var or: [Choice]
    var state: State
}

private struct Envelope<Answer: Decodable>: Decodable { var data: Answer? }

private struct Problems: Decodable {
    struct Problem: Decodable {
        struct Extensions: Decodable {
            var code: String?
            var type: String?
        }
        var extensions: Extensions?

        var failure: TaskFailure {
            let labels = [extensions?.code, extensions?.type].compactMap { $0?.lowercased().filter(\.isLetter) }
            if labels.contains("ratelimited") { return .rateLimited(until: RetryAfter.date(nil, now: Date())) }
            if labels.contains("authenticationerror") { return .refused }
            if labels.contains("forbidden") { return .forbidden }
            return .unreadable
        }
    }
    var errors: [Problem]?
}

private struct ChangeData: Decodable {
    struct Change: Decodable { var success: Bool }
    var change: Change
}

private struct ViewerData: Decodable {
    struct Nodes<Node: Decodable>: Decodable { var nodes: [Node] }
    struct Team: Decodable { var id, name: String }
    struct Issues: Decodable {
        struct PageInfo: Decodable {
            var hasNextPage: Bool
            var endCursor: String?
        }
        var nodes: [Issue]
        var pageInfo: PageInfo
    }
    struct Viewer: Decodable {
        var id: String
        var teams: Nodes<Team>
        var assignedIssues: Issues
    }
    var viewer: Viewer
}

private struct Issue: Decodable {
    struct Reference: Decodable { var id: String }
    struct DoneState: Decodable {
        var id: String
        var position: Double
    }
    struct Team: Decodable { var states: ViewerData.Nodes<DoneState> }
    var id, identifier, title, url: String
    var dueDate: String?
    var priority: Double
    var state: Reference
    var team: Team

    func item(_ calendar: Calendar) -> TaskItem {
        let done = team.states.nodes.min { $0.position < $1.position }
        return TaskItem(source: .linear, key: id, title: title, due: dueDate.flatMap { Stamp.due($0, calendar) },
                        priority: [1: .urgent, 2: .high, 3: .medium, 4: .low][Int(priority)] ?? .none,
                        code: identifier, links: links,
                        workflow: done.map { .init(open: state.id, done: $0.id) })
    }

    /// The address comes from the server, so only Linear's own site is opened.
    private var links: [URL] {
        guard let web = URL(string: url), web.scheme == "https", web.host() == "linear.app" else { return [] }
        return [URL(string: "linear:/\(web.path())"), web].compactMap { $0 }
    }
}
