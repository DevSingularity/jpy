import Foundation

extension ConnectorID {
    static let linear = ConnectorID(
        rawValue: "linear", title: "Linear", symbol: "square.stack.3d.up", summary: "Issues assigned to you.",
        method: .token(page: URL(string: "https://linear.app/settings/account/security")!, hint: "Create a personal API key with read and write access."),
        component: .tasks, tasks: { LinearSource(token: $0, transport: $1) })
}

struct LinearSource: TaskSource {
    let id = ConnectorID.linear
    private let client: TaskClient
    private static let pageLimit = 5

    /// Personal API keys go in the header as they are, without "Bearer".
    init(token: String, transport: any TaskTransport) {
        client = TaskClient(host: "api.linear.app", authorization: token, transport: transport)
    }

    /// Many issues never get a due date, so work in progress counts as today's too.
    func today(_ query: TaskQuery) async throws -> TaskList {
        let ended = ["completed", "canceled", "duplicate"]
        var list = try await issues(Filter(or: [.init(dueDate: .init(lte: Stamp.day(query.now, query.calendar))), .init(state: .init(type: .init(eq: "started")))],
                                           state: .init(type: .init(nin: ended))), query, withDone: query.includesDone)
        if query.includesAhead {
            let days = Filter.Day(lte: Stamp.day(query.lastDayAhead, query.calendar), gt: Stamp.day(query.now, query.calendar))
            let ahead = try await issues(Filter(or: [.init(dueDate: days), .init(dueDate: .init(null: true))], state: .init(type: .init(nin: ended + ["started"]))), query, withDone: false)
            list.look(ahead: ahead.items, query, hasMore: ahead.hasMore)
        }
        return list
    }

    private func issues(_ filter: Filter, _ query: TaskQuery, withDone: Bool) async throws -> TaskList {
        let day = query.day
        let done = DoneFilter(completedAt: .init(gte: day.start.formatted(.iso8601), lt: day.end.formatted(.iso8601)))
        var list = TaskList(items: [], places: [])
        var seen: Set<String> = []
        var cursor: String?
        for page in 0..<Self.pageLimit {
            let viewer = try await run(Self.listQuery, ListVariables(filter: filter, done: done, withDone: withDone && page == 0, after: cursor), as: ViewerData.self).viewer
            if page == 0 {
                list.places = viewer.teams.nodes.map { TaskPlace(source: .linear, key: $0.id, title: $0.name, assignee: viewer.id, keepsTime: false) }
                list.done = viewer.done?.nodes.map { $0.item(query.calendar, isDone: true) } ?? []
            }
            list.items += viewer.assignedIssues.nodes.filter { seen.insert($0.id).inserted }.map { $0.item(query.calendar) }
            cursor = viewer.assignedIssues.pageInfo.endCursor
            list.hasMore = viewer.assignedIssues.pageInfo.hasNextPage && cursor != nil
            guard list.hasMore else { break }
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

    /// Linear due dates have no time.
    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) async throws {
        let query = "mutation($id: String!, $due: TimelessDate) { change: issueUpdate(id: $id, input: { dueDate: $due }) { success } }"
        try await change(query, ["id": item.key, "due": Stamp.day(due.date, calendar)])
    }

    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) async throws {
        guard let assignee = place.assignee else { throw TaskFailure.unreadable }
        let query = """
        mutation($id: String!, $title: String!, $team: String!, $assignee: String!, $due: TimelessDate) {
          change: issueCreate(input: { id: $id, title: $title, teamId: $team, assigneeId: $assignee, dueDate: $due }) { success }
        }
        """
        let id = (draft.id ?? UUID()).uuidString.lowercased()
        var variables = ["id": id, "title": draft.title, "team": place.key, "assignee": assignee]
        if let due = draft.due { variables["due"] = Stamp.day(due.date, calendar) }
        do { try await change(query, variables) } catch TaskFailure.unreadable {
            // An earlier try can have arrived without its answer. Then this one is refused, as the id is taken.
            let found = try? await run("query($id: String!) { issue(id: $id) { id } }", ["id": id], as: IssueData.self)
            guard found?.issue.id == id else { throw TaskFailure.unreadable }
        }
    }

    private func change(_ query: String, _ variables: [String: String]) async throws {
        guard try await run(query, variables, as: ChangeData.self).change.success else { throw TaskFailure.unreadable }
    }

    private func run<Variables: Encodable, Answer: Decodable>(_ query: String, _ variables: Variables, as: Answer.Type) async throws -> Answer {
        let body = try JSONEncoder().encode(Question(query: query, variables: variables))
        // GraphQL reports errors inside a normal answer, and Linear sends its rate limit with status 400.
        let data = try await client.send("/graphql", body: body, method: "POST", readsBadRequests: true)
        if let error = try JSONDecoder().decode(Problems.self, from: data).errors?.first { throw error.failure }
        guard let answer = try JSONDecoder().decode(Envelope<Answer>.self, from: data).data else { throw TaskFailure.unreadable }
        return answer
    }

    private static let listQuery = """
    query($filter: IssueFilter, $done: IssueFilter, $withDone: Boolean!, $after: String) {
      viewer {
        id
        teams(first: 50) { nodes { id name } }
        assignedIssues(first: 50, after: $after, filter: $filter) {
          nodes { ...issue }
          pageInfo { hasNextPage endCursor }
        }
        done: assignedIssues(first: 50, orderBy: updatedAt, filter: $done) @include(if: $withDone) { nodes { ...issue } }
      }
    }
    fragment issue on Issue {
      id identifier title description url dueDate priority
      state { id }
      team { id states(first: 5, filter: { type: { eq: "completed" } }) { nodes { id position } } }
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
    var done: DoneFilter
    var withDone: Bool
    var after: String?
}

private struct Filter: Encodable {
    struct Text: Encodable {
        var eq: String?
        var nin: [String]?
    }
    struct State: Encodable { var type: Text }
    struct Day: Encodable {
        var lte: String?
        var gt: String?
        var null: Bool?
    }
    struct Choice: Encodable {
        var dueDate: Day?
        var state: State?
    }
    var or: [Choice]
    var state: State
}

private struct DoneFilter: Encodable {
    struct Span: Encodable { var gte, lt: String }
    var completedAt: Span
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

private struct IssueData: Decodable {
    struct Found: Decodable { var id: String }
    var issue: Found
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
        var done: Nodes<Issue>?
    }
    var viewer: Viewer
}

private struct Issue: Decodable {
    struct Reference: Decodable { var id: String }
    struct DoneState: Decodable {
        var id: String
        var position: Double
    }
    struct Team: Decodable {
        var id: String
        var states: ViewerData.Nodes<DoneState>
    }
    var id, identifier, title, url: String
    var description, dueDate: String?
    var priority: Double
    var state: Reference
    var team: Team

    /// An issue that arrives finished has no state to go back to.
    func item(_ calendar: Calendar, isDone: Bool = false) -> TaskItem {
        let done = isDone ? nil : team.states.nodes.min { $0.position < $1.position }
        return TaskItem(source: .linear, key: id, title: title, due: dueDate.flatMap { Stamp.due($0, calendar) },
                        priority: [1: .urgent, 2: .high, 3: .medium, 4: .low][priority] ?? .none,
                        code: identifier, links: links,
                        workflow: done.map { .init(open: state.id, done: $0.id) }, place: TaskPlace.id(.linear, team.id), note: TaskItem.note(description), knowsStateBefore: done != nil)
    }

    /// The address comes from the server, so only Linear's own site is opened.
    private var links: [URL] {
        guard let web = URL(string: url), web.scheme == "https", web.host() == "linear.app" else { return [] }
        return [URL(string: "linear:/\(web.path())"), web].compactMap { $0 }
    }
}
