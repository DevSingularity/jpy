import Foundation
import os
import EventKit
import Testing
@testable import JPYKit

private let newYork: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    calendar.locale = Locale(identifier: "en_GB")
    return calendar
}()

/// March 2026. The 11th is a Wednesday.
private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    newYork.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
}

private let noon = at(11, 12)

private final class FakeTransport: TaskTransport, @unchecked Sendable {
    struct Reply {
        var status = 200
        var headers: [String: String] = [:]
        var body = "{}"
        var error: URLError?
    }

    private let lock = NSLock()
    private var seen: [URLRequest] = []
    private var answer: (URLRequest) -> Reply

    init(_ answer: @escaping (URLRequest) -> Reply) { self.answer = answer }

    var requests: [URLRequest] { lock.withLock { seen } }
    func respond(_ answer: @escaping (URLRequest) -> Reply) { lock.withLock { self.answer = answer } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply = lock.withLock {
            seen.append(request)
            return answer(request)
        }
        if let error = reply.error { throw error }
        return (Data(reply.body.utf8), HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.headers)!)
    }
}

private final class FakeReminders: RemindersProvider, @unchecked Sendable {
    let id = ConnectorID.reminders
    let access: RemindersAccess
    private let lock = NSLock()
    private var open: [TaskItem]
    private var done: [TaskItem]
    private var log: [String] = []
    private let completeFails: Bool
    var moveFails: Bool
    private let places: [TaskPlace]
    /// Waits before it moves this task.
    var hold: (key: String, gate: Gate)?

    init(_ open: [TaskItem] = [], done: [TaskItem] = [], access: RemindersAccess = .granted, completeFails: Bool = false, moveFails: Bool = false,
         places: [TaskPlace] = [home, errands]) {
        self.places = places
        self.moveFails = moveFails
        self.open = open
        self.done = done
        self.access = access
        self.completeFails = completeFails
    }

    var all: [String] { lock.withLock { log } }
    var writes: [String] { all.filter { !$0.hasPrefix("today") } }
    private func note(_ text: String, _ change: () -> Void = {}) { lock.withLock { log.append(text); change() } }

    func requestAccess() async { note("ask") }
    func today(_ query: TaskQuery) async -> TaskList {
        note("today" + (query.includesDone ? " with done" : "") + (query.includesAhead ? " and ahead" : ""))
        return lock.withLock {
            var list = TaskList(items: open.filter { $0.due.map { $0.date < query.day.end } ?? false }, places: places, done: query.includesDone ? done : [])
            if query.includesAhead { list.look(ahead: open, query) }
            return list
        }
    }
    func complete(_ item: TaskItem) async throws {
        note("complete \(item.key)")
        if completeFails { throw TaskFailure.notFound }
        lock.withLock { open.removeAll { $0.id == item.id } }
    }
    func undoComplete(_ item: TaskItem) async {
        note("undo \(item.key)") {
            open.append(item)
            done.removeAll { $0.id == item.id }
        }
    }
    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) async throws {
        note("move \(item.key) to \(due.label(at: noon, calendar: calendar, locale: Locale(identifier: "en_GB")))")
        if let hold, hold.key == item.key { await hold.gate.wait() }
        if moveFails { throw TaskFailure.notFound }
        lock.withLock {
            open.removeAll { $0.id == item.id }
            var moved = item
            (moved.due, moved.isAhead) = (due, false)
            open.append(moved)
        }
    }
    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) async { note("add \(draft.title) to \(place.title)") }
}

private let home = TaskPlace(source: .reminders, key: "home", title: "Home", isDefault: true)
private let errands = TaskPlace(source: .reminders, key: "errands", title: "Errands")
private let inbox = TaskPlace(source: .todoist, key: "in", title: "Inbox", isDefault: true)

/// Holds every wait until the test lets it end.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async { await withCheckedContinuation { next in lock.withLock { waiting.append(next) } } }
    func release() {
        let ready = lock.withLock {
            defer { waiting = [] }
            return waiting
        }
        ready.forEach { $0.resume() }
    }
}

private func reminder(_ key: String, _ due: TaskDue? = .day(at(11)), _ priority: TaskPriority = .none, repeating: Bool = false, in place: TaskPlace = home) -> TaskItem {
    TaskItem(source: .reminders, key: key, title: key, due: due, priority: priority, isRepeating: repeating, place: place.id)
}

private func todoistPage(_ tasks: [String], next: String? = nil) -> String {
    #"{"results":[\#(tasks.joined(separator: ","))],"next_cursor":\#(next.map { "\"\($0)\"" } ?? "null")}"#
}

private func todoistTask(_ id: String, _ content: String = "Task", date: String? = "2026-03-11", priority: Int = 1, recurring: Bool = false) -> String {
    let due = date.map { #"{"date":"\#($0)","timezone":null,"string":"x","lang":"en","is_recurring":\#(recurring)}"# } ?? "null"
    return #"{"id":"\#(id)","content":"\#(content)","project_id":"in","priority":\#(priority),"due":\#(due),"checked":false}"#
}

private let projects = #"{"results":[{"id":"in","name":"Inbox","inbox_project":true},{"id":"old","name":"Old","is_frozen":true}],"next_cursor":null}"#

/// Answers for Todoist: the list by default, its projects, and new tasks.
private func todoist(_ tasks: String...) -> (URLRequest) -> FakeTransport.Reply {
    { request in
        if let command = addCommand(request) { return .init(body: #"{"sync_status":{"\#(command.uuid)":"ok"}}"#) }
        return .init(body: request.url!.path().hasSuffix("/projects") ? projects : todoistPage(tasks))
    }
}

private struct AddCommand: Decodable {
    struct Due: Decodable { var date: String }
    struct Arguments: Decodable {
        var id, content, project_id: String?
        var due: Due?
    }
    var type, uuid: String
    var args: Arguments
}

private func addCommand(_ request: URLRequest) -> AddCommand? {
    guard request.url!.path().hasSuffix("/sync"), let body = request.httpBody,
          let json = String(decoding: body, as: UTF8.self).dropFirst("commands=".count).removingPercentEncoding else { return nil }
    return (try? JSONDecoder().decode([AddCommand].self, from: Data(json.utf8)))?.first
}

private let linearPage = """
{"data":{"viewer":{"id":"me","teams":{"nodes":[{"id":"t1","name":"Engineering"},{"id":"t2","name":"Design"}]},
"assignedIssues":{"nodes":[{"id":"i1","identifier":"ENG-1","title":"Fix it","url":"https://linear.app/acme/issue/ENG-1/fix-it","dueDate":"2026-03-10",
"priority":1,"state":{"id":"doing"},"team":{"id":"t1","states":{"nodes":[{"id":"shipped","position":9},{"id":"done","position":2}]}}},
{"id":"i2","identifier":"ENG-2","title":"Odd link","url":"https://example.com/x","dueDate":null,"priority":0,"state":{"id":"doing"},"team":{"id":"t1","states":{"nodes":[]}}}],
"pageInfo":{"hasNextPage":false,"endCursor":null}},
"done":{"nodes":[{"id":"i9","identifier":"ENG-9","title":"Shipped","url":"https://linear.app/acme/issue/ENG-9/x","dueDate":null,
"priority":0,"state":{"id":"done"},"team":{"id":"t1","states":{"nodes":[{"id":"done","position":2}]}}}]}}}}
"""

private let query = TaskQuery(now: noon, calendar: newYork)

@Suite struct TaskClientTests {
    @Test func todoistReadsWhatWasFinishedToday() async throws {
        let transport = FakeTransport { request in
            request.url!.path().contains("/completed/")
                ? .init(body: #"{"items":[\#(todoistTask("x", "Done one"))],"next_cursor":null}"#) : todoist()(request)
        }
        var query = query
        #expect(try await TodoistSource(token: "t", transport: transport).today(query).done.isEmpty)
        #expect(!transport.requests.contains { $0.url!.path().contains("/completed/") })
        query.includesDone = true
        #expect(try await TodoistSource(token: "t", transport: transport).today(query).done.map(\.title) == ["Done one"])
        let request = try #require(transport.requests.first { $0.url!.path().contains("/completed/") })
        let values = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.reduce(into: [:]) { $0[$1.name] = $1.value }
        #expect(values["since"] == "2026-03-11T04:00:00Z")
        #expect(values["until"] == "2026-03-12T04:00:00Z")
    }

    @Test func aListThatGoesOnSaysSo() async throws {
        let transport = FakeTransport { request in
            if request.url!.path().hasSuffix("/projects") { return .init(body: projects) }
            let cursor = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "cursor" }?.value
            let page = Int(cursor ?? "1") ?? 1
            return .init(body: todoistPage([todoistTask(String(page))], next: String(page + 1)))
        }
        let list = try await TodoistSource(token: "fixture", transport: transport).today(query)
        #expect(list.items.count == 5 && list.hasMore)
        let short = FakeTransport(todoist(todoistTask("a")))
        #expect(try await !TodoistSource(token: "fixture", transport: short).today(query).hasMore)
        let linear = linearPage.replacing(#""hasNextPage":false"#, with: #""hasNextPage":true"#).replacing(#""endCursor":null"#, with: #""endCursor":"next""#)
        #expect(try await LinearSource(token: "fixture", transport: FakeTransport { _ in .init(body: linear) }).today(query).hasMore)
    }

    @Test func aDayThatComesEveryFourYearsIsFound() throws {
        var calendar = Calendar.gregorian(in: .gmt)
        calendar.locale = Locale(identifier: "en_US")
        let now = try #require(ISO8601DateFormatter().date(from: "2025-03-01T10:00:00Z")), leap = try #require(ISO8601DateFormatter().date(from: "2028-02-29T00:00:00Z"))
        #expect(QuickEntry(now: now, calendar: calendar).parse("Book trip 29 February").due == .day(leap))
        #expect(QuickEntry(now: now, calendar: calendar).parse("Book trip 30 February").due == nil)
    }

    @Test func todoistReadsEveryPage() async throws {
        let transport = FakeTransport { request in
            if request.url!.path().hasSuffix("/projects") { return .init(body: projects) }
            return request.url!.query()!.contains("cursor=next.1")
                ? .init(body: todoistPage([todoistTask("b"), todoistTask("c", "Read [the plan](https://x.y) **now**", date: "2026-03-11T14:30:00.000000", priority: 4)]))
                : .init(body: todoistPage([todoistTask("a", date: "2026-03-11T18:00:00Z", recurring: true), todoistTask("b")], next: "next.1"))
        }
        let list = try await TodoistSource(token: "secret", transport: transport).today(query)
        let items = list.items
        #expect(items.map(\.key) == ["a", "b", "c"])
        #expect(items[0].due == .time(at(11, 14)))
        #expect(items[0].isRepeating)
        #expect(items[1].due == .day(at(11)))
        #expect(items[1].priority == .none)
        #expect(items[2].title == "Read the plan now")
        #expect(items[2].due == .time(at(11, 14, 30)))
        #expect(items[2].priority == .urgent)
        #expect(items[0].place == inbox.id)
        #expect(list.places.map(\.title) == ["Inbox", "Old"])
        #expect(list.places.map(\.acceptsTasks) == [true, false])
        #expect(list.places[0].isDefault)
        let first = try #require(transport.requests.first { $0.url!.path().hasSuffix("/filter") })
        #expect(first.url?.host() == "api.todoist.com")
        #expect(URLComponents(url: first.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "(today | overdue) & !assigned to: others")
    }

    @Test func servicesReadAheadOnlyWhenAsked() async throws {
        var ahead = query
        ahead.includesAhead = true
        let todoist = FakeTransport { request in
            if request.url!.path().hasSuffix("/projects") { return .init(body: projects) }
            let isAhead = request.url!.query()?.contains("no%20date") == true
            return .init(body: todoistPage(isAhead ? [todoistTask("a"), todoistTask("b", date: "2026-03-14"), todoistTask("c", date: nil), todoistTask("late", date: "2026-03-01")] : [todoistTask("a")]))
        }
        let source = TodoistSource(token: "secret", transport: todoist)
        #expect(try await source.today(query).items.map(\.key) == ["a"])
        #expect(todoist.requests.count == 2)
        let items = try await source.today(ahead).items
        #expect(items.map(\.key) == ["a", "b", "c"] && items.map(\.isAhead) == [false, true, true])

        let linear = FakeTransport { _ in .init(body: linearPage.replacingOccurrences(of: "2026-03-10", with: "2026-03-13")) }
        _ = try await LinearSource(token: "secret", transport: linear).today(query)
        #expect(linear.requests.count == 1)
        _ = try await LinearSource(token: "secret", transport: linear).today(ahead)
        let body = linear.requests.last.flatMap(\.httpBody).map { String(decoding: $0, as: UTF8.self) } ?? ""
        #expect(linear.requests.count == 3 && body.contains(#""null":true"#) && body.contains(#""lte":"2026-03-18""#) && body.contains(#""started""#))
    }

    @Test func aLongListWithoutDatesIsCut() {
        var list = TaskList(items: [], places: [])
        list.look(ahead: (1...300).map { reminder("\($0)", nil) } + [reminder("soon", .day(at(12)))], query)
        #expect(list.items.count == TaskList.aheadLimit && list.items.first?.key == "soon" && list.hasMoreAhead)
    }

    @Test func tokensStayInTheHeaderOfTheirOwnHost() async throws {
        let transport = FakeTransport { $0.url!.host() == "api.linear.app" ? .init(body: linearPage) : todoist()($0) }
        _ = try await TodoistSource(token: "secret", transport: transport).today(query)
        _ = try await LinearSource(token: "secret", transport: transport).today(query)
        let requests = transport.requests
        #expect(requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer secret", "Bearer secret", "secret"])
        for request in requests {
            #expect(request.url?.scheme == "https")
            #expect(request.url?.absoluteString.contains("secret") == false)
            #expect(String(data: request.httpBody ?? Data(), encoding: .utf8)?.contains("secret") == false)
        }
    }

    @Test func linearDecodesIssuesAndTeams() async throws {
        let list = try await LinearSource(token: "k", transport: FakeTransport { _ in .init(body: linearPage) }).today(query)
        #expect(list.places.map(\.title) == ["Engineering", "Design"])
        #expect(list.items[0].place == "linear/t1")
        #expect(list.done.map(\.canReopen) == [false])
        #expect(list.items[0].due == .day(at(10)))
        #expect(list.items[0].priority == .urgent)
        #expect(list.items[0].workflow == .init(open: "doing", done: "done"))
        #expect(list.items[0].links.map(\.absoluteString) == ["linear://acme/issue/ENG-1/fix-it", "https://linear.app/acme/issue/ENG-1/fix-it"])
        #expect(list.items[1].links.isEmpty)
        #expect(list.items[1].due == nil)
    }

    @Test func linearReportsProblemsInsideAGoodAnswer() async {
        func failure(_ code: String) async -> TaskFailure? {
            let transport = FakeTransport { _ in .init(body: #"{"errors":[{"message":"token k is bad","extensions":{"code":"\#(code)"}}]}"#) }
            do { _ = try await LinearSource(token: "k", transport: transport).today(query) } catch { return TaskFailure(error) }
            return nil
        }
        #expect(await failure("AUTHENTICATION_ERROR") == .refused)
        #expect(await failure("SOMETHING") == .unreadable)
        if case .rateLimited = await failure("RATELIMITED") {} else { Issue.record("Expected a rate limit") }
    }

    @Test func linearSendsItsRateLimitAsABadRequest() async {
        func failure(_ body: String) async -> TaskFailure? {
            do { _ = try await LinearSource(token: "k", transport: FakeTransport { _ in .init(status: 400, body: body) }).today(query) } catch { return TaskFailure(error) }
            return nil
        }
        if case .rateLimited = await failure(#"{"errors":[{"message":"slow down","extensions":{"code":"RATELIMITED"}}]}"#) {} else { Issue.record("Expected a rate limit") }
        #expect(await failure("Bad request") == .unreadable)
    }

    @Test func linearSurvivesAnAbsurdPriority() async throws {
        let page = linearPage.replacing(#/"priority":\s*1\b/#, with: #""priority":1e300"#)
        #expect(page != linearPage)
        let list = try await LinearSource(token: "k", transport: FakeTransport { _ in .init(body: page) }).today(query)
        #expect(list.items[0].priority == .none)
    }

    @Test func aTaskThatStaysInItsTimeZoneKeepsIt() async throws {
        let task = #"{"id":"a","content":"Call","project_id":"in","priority":1,"due":{"date":"2026-03-11T14:00:00Z","timezone":"Europe/London","is_recurring":false}}"#
        let transport = FakeTransport(todoist(task)), source = TodoistSource(token: "t", transport: transport)
        let item = try #require(try await source.today(query).items.first), due = try #require(item.due)
        #expect(due == .time(at(11, 10)))
        try await source.move(item, to: due.moved(to: at(12), now: noon, calendar: newYork), calendar: newYork)
        let body = String(decoding: transport.requests.last?.httpBody ?? Data(), as: UTF8.self).removingPercentEncoding ?? ""
        #expect(body.contains("2026-03-12T14:00:00Z") && body.replacing("\\/", with: "/").contains("Europe/London"))
    }

    @Test func movingATaskThatIsGoneSaysSo() async throws {
        // Gone between the look at it and the move.
        let transport = FakeTransport { request in
            addCommand(request).map { .init(body: #"{"sync_status":{"\#($0.uuid)":{"error_code":22,"http_code":404}}}"#) } ?? .init()
        }
        await #expect(throws: TaskFailure.notFound) {
            try await TodoistSource(token: "t", transport: transport).move(reminder("a"), to: .day(at(12)), calendar: newYork)
        }
    }

    @Test func todayPickedJustBeforeMidnightIsNotYesterday() {
        #expect(TaskDue.day(at(9)).moved(to: at(10), now: at(11, 0, 1), calendar: newYork) == .day(at(11)))
    }

    @Test func linearMovesIssuesBothWays() async throws {
        let transport = FakeTransport { _ in .init(body: #"{"data":{"change":{"success":true}}}"#) }
        let source = LinearSource(token: "k", transport: transport)
        let item = TaskItem(source: .linear, key: "i1", title: "Fix", workflow: .init(open: "doing", done: "done"))
        try await source.complete(item)
        try await source.undoComplete(item)
        let states = try transport.requests.map {
            try #require(JSONSerialization.jsonObject(with: $0.httpBody!) as? [String: Any])["variables"] as? [String: String]
        }
        #expect(states.map { $0?["state"] } == ["done", "doing"])
        await #expect(throws: TaskFailure.unreadable) { try await source.complete(TaskItem(source: .linear, key: "i2", title: "No done state")) }
    }

    @Test func todoistAddsDatesAndTimes() async throws {
        let transport = FakeTransport(todoist())
        let source = TodoistSource(token: "t", transport: transport)
        try await source.add(.init(title: "A & b=c+d", due: .day(at(12))), to: inbox, calendar: newYork)
        try await source.add(.init(title: "B", due: .time(at(12, 17))), to: inbox, calendar: newYork)
        try await source.add(.init(title: "C", due: nil), to: inbox, calendar: newYork)
        let commands = transport.requests.compactMap(addCommand)
        #expect(commands.map(\.args.content) == ["A & b=c+d", "B", "C"] && commands.allSatisfy { $0.type == "item_add" && $0.args.project_id == "in" })
        #expect(commands.map(\.args.due?.date) == ["2026-03-12", "2026-03-12T17:00:00", nil])
        #expect(Set(commands.map(\.uuid)).count == 3)
        #expect(transport.requests.allSatisfy { $0.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded" })
    }

    @Test func servicesMoveATaskToAnotherDay() async throws {
        let todoistTransport = FakeTransport(todoist()), todoist = TodoistSource(token: "t", transport: todoistTransport)
        let task = TaskItem(source: .todoist, key: "a", title: "A", due: .day(at(11)))
        try await todoist.move(task, to: .day(at(12)), calendar: newYork)
        try await todoist.move(task, to: .time(at(13, 9)), calendar: newYork)
        let commands = todoistTransport.requests.compactMap(addCommand)
        #expect(commands.map(\.args.due?.date) == ["2026-03-12", "2026-03-13T09:00:00"])
        // Nothing but the date is sent, so nothing else can change.
        #expect(commands.allSatisfy { $0.type == "item_update" && $0.args.id == "a" && $0.args.content == nil && $0.args.project_id == nil })

        let linear = FakeTransport { _ in .init(body: #"{"data":{"change":{"success":true}}}"#) }
        try await LinearSource(token: "k", transport: linear).move(TaskItem(source: .linear, key: "i1", title: "Fix"), to: .day(at(12)), calendar: newYork)
        let sent = try #require(JSONSerialization.jsonObject(with: linear.requests[0].httpBody!) as? [String: Any])["variables"] as? [String: String]
        #expect(sent == ["id": "i1", "due": "2026-03-12"])
    }

    @Test func todoistLeavesATaskThatRepeatsByNow() async throws {
        let transport = FakeTransport { request in
            request.url!.path().hasSuffix("/tasks/a") ? .init(body: todoistTask("a", recurring: true)) : todoist()(request)
        }
        let task = TaskItem(source: .todoist, key: "a", title: "A", due: .day(at(11)))
        await #expect(throws: TaskFailure.repeats) { try await TodoistSource(token: "t", transport: transport).move(task, to: .day(at(12)), calendar: newYork) }
        #expect(transport.requests.compactMap(addCommand).isEmpty)
    }

    @Test func notesComeAlong() async throws {
        let page = todoistPage([todoistTask("a").replacing(#""checked""#, with: #""description":" Ring twice \n","checked""#), todoistTask("b")])
        let transport = FakeTransport { .init(body: $0.url!.path().hasSuffix("/projects") ? projects : page) }
        #expect(try await TodoistSource(token: "t", transport: transport).today(query).items.map(\.note) == ["Ring twice", nil])
        let issues = linearPage.replacing(#""title":"Fix it""#, with: #""title":"Fix it","description":"Steps""#)
        #expect(try await LinearSource(token: "k", transport: FakeTransport { _ in .init(body: issues) }).today(query).items.map(\.note) == ["Steps", nil])
    }

    @Test func todoistReportsAProblemInsideAGoodAnswer() async {
        let id = UUID()
        func failure(_ result: String) async -> TaskFailure? {
            let transport = FakeTransport { _ in .init(body: #"{"sync_status":{"\#(id.uuidString.lowercased())":\#(result)}}"#) }
            do { try await TodoistSource(token: "t", transport: transport).add(.init(title: "A", id: id), to: inbox, calendar: newYork) } catch { return TaskFailure(error) }
            return nil
        }
        #expect(await failure(#""ok""#) == nil)
        #expect(await failure(#"{"error_code":20,"error":"no","http_code":400}"#) == .server(status: 400))
        #expect(await failure(#"{"error":"no","http_code":403}"#) == .forbidden)
        #expect(await failure(#"{"error":"no"}"#) == .unreadable)
    }

    /// The first try arrived but its answer did not, so Linear refuses the second one.
    @Test func linearTakesATaskThatIsAlreadyThereAsAdded() async throws {
        let id = UUID(), known = id.uuidString.lowercased()
        func add(found: String) async -> TaskFailure? {
            let transport = FakeTransport { request in
                String(decoding: request.httpBody!, as: UTF8.self).contains("issueCreate")
                    ? .init(body: #"{"errors":[{"message":"taken","extensions":{"code":"INPUT_ERROR"}}]}"#)
                    : .init(body: #"{"data":{"issue":{"id":"\#(found)"}}}"#)
            }
            let team = TaskPlace(source: .linear, key: "t1", title: "Engineering", assignee: "me")
            do { try await LinearSource(token: "k", transport: transport).add(.init(title: "A", id: id), to: team, calendar: newYork) } catch { return TaskFailure(error) }
            #expect(transport.requests.count == 2 && String(decoding: transport.requests[0].httpBody!, as: UTF8.self).contains(known))
            return nil
        }
        #expect(await add(found: known) == nil)
        #expect(await add(found: "other") == .unreadable)
    }

    @Test(arguments: [(401, TaskFailure.refused), (403, .forbidden), (404, .notFound), (302, .server(status: 302)), (503, .server(status: 503))])
    func statusCodes(status: Int, expected: TaskFailure) async {
        let source = TodoistSource(token: "t", transport: FakeTransport { _ in .init(status: status, body: "t") })
        await #expect(throws: expected) { try await source.today(query) }
    }

    @Test func retryAfterTakesSecondsOrADate() {
        let now = Date(timeIntervalSince1970: 1_773_230_400)
        #expect(RetryAfter.date("30", now: now) == now + 30)
        #expect(RetryAfter.date("Wed, 11 Mar 2026 12:02:00 GMT", now: now) == now + 120)
        #expect(RetryAfter.date(nil, now: now) == now + 60)
        #expect(RetryAfter.date("nan", now: now) == now + 60)
        #expect(RetryAfter.date("999999", now: now) == now + 3600)
    }

    @Test func cancellationIsNotAFailure() {
        #expect(TaskFailure(CancellationError()) == nil)
        #expect(TaskFailure(URLError(.cancelled)) == nil)
        #expect(TaskFailure(URLError(.notConnectedToInternet)) == .offline)
    }
}

@Suite struct TaskOrderTests {
    @Test func overdueThenTimeThenPriority() {
        let items = [
            TaskItem(source: .linear, key: "none", title: "none"),
            TaskItem(source: .todoist, key: "low", title: "a", due: .day(at(11)), priority: .low),
            TaskItem(source: .todoist, key: "high", title: "b", due: .day(at(11)), priority: .high),
            reminder("evening", .time(at(11, 18))),
            reminder("afternoon", .time(at(11, 14))),
            reminder("morning", .time(at(11, 9))),
            reminder("yesterday", .day(at(10))),
        ]
        #expect(items.inReadingOrder(at: noon, calendar: newYork).map(\.key) == ["yesterday", "morning", "afternoon", "evening", "high", "low", "none"])
    }

    @Test func priorityOrder() {
        let items = [reminder("late low", .day(at(9)), .low), reminder("soon", .time(at(11, 13))), reminder("urgent", .day(at(11)), .urgent)]
        func keys(_ order: TasksOptions.Order, _ overdueFirst: Bool) -> [String] {
            items.inReadingOrder(at: noon, calendar: newYork, order: order, overdueFirst: overdueFirst).map(\.key)
        }
        #expect(keys(.due, true) == ["late low", "soon", "urgent"])
        #expect(keys(.due, false) == ["soon", "urgent", "late low"])
        #expect(keys(.priority, true) == ["late low", "urgent", "soon"])
        #expect(keys(.priority, false) == ["urgent", "late low", "soon"])
    }

    @Test func groupsFollowTheServices() {
        var loose = reminder("loose")
        loose.place = "gone"
        let groups = [reminder("b", in: errands), loose, reminder("a")].grouped(by: [home, errands, inbox])
        #expect(groups.map(\.title) == ["Home", "Errands", "Other"])
        #expect(groups.map { $0.items.map(\.key) } == [["a"], ["b"], ["loose"]])
    }

    @Test func glance() {
        let items = [reminder("late", .time(at(11, 9))), reminder("dinner", .time(at(11, 19))), reminder("call", .time(at(11, 12, 5))), reminder("day")]
        #expect(TaskGlance.next(in: items, at: noon, calendar: newYork)?.key == "call")
        #expect(TaskGlance.nextWake(after: noon, items: items, calendar: newYork) == at(11, 12, 5) + 1)
        #expect(TaskGlance.nextWake(after: noon, items: [], calendar: newYork) == at(11, 12, 15))
        #expect(TaskGlance.nextWake(after: at(11, 23, 58), items: [], calendar: newYork) == at(12))
        #expect(TaskGlance.short("Pick up milk") == "Pick up milk")
        #expect(TaskGlance.short("Send invoice to Northwind") == "Send invoice")
        #expect(TaskGlance.short("Pick up the parcel") == "Pick up the")
        #expect(TaskGlance.short("Donaudampfschiff") == "Donaudampfs…")
    }

    @Test func oldOptionsStillLoad() {
        func options(_ json: String) -> TasksOptions { Preferences.decode(Data(json.utf8)).tasksOptions }
        #expect(options("{}") == TasksOptions())
        #expect(options(#"{"tasksOptions":{}}"#) == TasksOptions())
        #expect(options(#"{"tasksOptions":{"order":"priority","gone":1}}"#) == TasksOptions(order: .priority))
        var values = PreferenceValues()
        values.tasksOptions = TasksOptions(hiddenPlaces: ["a"], grouping: .list, showsDone: true, destination: "b", defaultDue: .none, closed: .next)
        #expect(Preferences.decode(Preferences.encode(values)) == values)
    }

    @Test func labels() {
        let locale = Locale(identifier: "en_GB")
        func label(_ due: TaskDue) -> String { due.label(at: noon, calendar: newYork, locale: locale) }
        #expect(label(.day(at(11))) == "Today")
        #expect(label(.time(at(11, 14))) == "14:00")
        #expect(label(.time(at(10, 14))) == "Yesterday")
        #expect(label(.day(at(2))) == "2 Mar")
        #expect(label(.time(at(12, 15))) == "Tomorrow, 15:00")
        #expect(label(.day(at(13))) == "Fri")
    }

    /// A stand-in for macOS. The question itself, which sets the first answer after a refusal, cannot be asked in a test.
    @Test func theRemindersStoreNoticesAccessGivenLater() async {
        let answer = OSAllocatedUnfairLock(initialState: EKAuthorizationStatus.denied)
        let source = RemindersSource { answer.withLock { $0 } }
        #expect(source.access == .denied)
        #expect(await !source.accessChanged(), "The first answer is no change")
        answer.withLock { $0 = .fullAccess }
        #expect(source.access == .granted)
        #expect(await source.accessChanged())
        #expect(await !source.accessChanged(), "Once is enough")
    }

    @Test func movingKeepsTheTimeUnlessItIsOver() {
        func moved(_ due: TaskDue, _ day: Int) -> TaskDue { due.moved(to: at(day, 5), now: noon, calendar: newYork) }
        #expect(moved(.day(at(9)), 12) == .day(at(12)))
        #expect(moved(.time(at(6, 9)), 12) == .time(at(12, 9)))
        #expect(moved(.time(at(6, 15)), 11) == .time(at(11, 15)))
        #expect(moved(.time(at(6, 9)), 11) == .day(at(11)))
        // Clocks go forward on the 8th, and an alert at 9 stays at 9.
        #expect(RemindersSource.moved(at(6, 9), from: .day(at(6)), to: .day(at(9)), calendar: newYork) == at(9, 9))
        #expect(!reminder("a", repeating: true).canMove && !reminder("a", nil).canMove && reminder("a").canMove)
    }

    @Test func remindersDates() {
        #expect(RemindersSource.due(DateComponents(year: 2026, month: 3, day: 11), calendar: newYork) == .day(at(11)))
        #expect(RemindersSource.due(DateComponents(timeZone: .gmt, year: 2026, month: 3, day: 11, hour: 18, minute: 0), calendar: newYork) == .time(at(11, 14)))
        #expect(RemindersSource.components(.day(at(11)), timeZone: newYork.timeZone).hour == nil)
        #expect([0, 1, 5, 9].map(RemindersSource.priority) == [.none, .high, .medium, .low])
    }
}

@Suite struct QuickEntryTests {
    @Test(arguments: [
        ("Buy milk", "Buy milk", nil),
        ("Buy milk today", "Buy milk", TaskDue.day(at(11))),
        ("Call Maya tomorrow at 5pm", "Call Maya", .time(at(12, 17))),
        ("Call Maya at 17:30 tomorrow", "Call Maya", .time(at(12, 17, 30))),
        ("Friday send invoice", "send invoice", .day(at(13))),
        ("Plan trip on wed", "Plan trip", .day(at(18))),
        ("Plan trip next friday", "Plan trip", .day(at(20))),
        ("Stand up 9am", "Stand up", .time(at(12, 9))),
        ("Stand up 3:15 pm", "Stand up", .time(at(11, 15, 15))),
        ("Lunch at noon tomorrow", "Lunch", .time(at(12, 12))),
        ("Pack tonight", "Pack", .time(at(11, 20))),
        ("Check oven in 20 minutes", "Check oven", .time(at(11, 12, 20))),
        ("Renew in 2 weeks", "Renew", .day(at(25))),
        ("Pay rent by 31 mar", "Pay rent", .day(at(31))),
        ("Pay rent March 31st", "Pay rent", .day(at(31))),
        ("Watch the sun", "Watch the sun", nil),
        ("Read chapter 12", "Read chapter 12", nil),
        ("tomorrow", "tomorrow", nil),
        ("Book 31 feb", "Book 31 feb", nil),
    ] as [(String, String, TaskDue?)])
    func dates(text: String, title: String, due: TaskDue?) {
        #expect(QuickEntry(now: noon, calendar: newYork).parse(text) == TaskDraft(title: title, due: due))
    }

    @Test func pastDatesMoveToNextYear() {
        let due = QuickEntry(now: noon, calendar: newYork).parse("Party 2 jan").due
        #expect(due == .day(newYork.date(from: DateComponents(year: 2027, month: 1, day: 2))!))
    }
}

@MainActor @Suite struct TasksModelTests {
    private final class Clock { var now = noon }
    private let clock = Clock()
    private let gate = Gate()

    private func connections(_ ids: ConnectorID...) -> Connections {
        let connections = Connections(store: MemorySecretStore(), defaults: nil)
        ids.forEach { try? connections.connect($0, token: "secret") }
        return connections
    }

    private func model(_ connections: Connections, _ reminders: FakeReminders = FakeReminders(access: .notAsked),
                       _ transport: FakeTransport = FakeTransport(todoist()), _ preferences: Preferences? = nil, folder: URL? = nil) -> TasksModel {
        TasksModel(connections: connections, reminders: reminders, transport: transport, calendar: newYork,
                   clock: { [clock] in clock.now }, pause: { [gate] _ in await gate.wait() }, preferences: preferences, folder: folder)
    }

    @Test func oneSyncOfRemindersIsReadOnce() async throws {
        let reminders = FakeReminders([reminder("Milk")])
        let model = model(connections(), reminders)
        model.start()
        model.setVisible(true)
        try await eventually("first read") { model.items.count == 1 }
        for _ in 1...5 {
            model.remindersChanged()
            for _ in 1...5 { await Task.yield() }
        }
        gate.release()
        try await eventually("read again") { reminders.all.count > 1 && model.loading.isEmpty }
        #expect(reminders.all == ["today", "today"])
    }

    @Test func nothingHappensUntilShown() async throws {
        let transport = FakeTransport(todoist())
        let connections = connections(.todoist)
        let model = model(connections, FakeReminders(access: .notAsked), transport)
        model.start()
        try? connections.connect(.linear, token: "other")
        #expect(model.loading.isEmpty)
        #expect(model.compact == nil)
        model.setVisible(true)
        try await eventually("loads when shown") { Set(transport.requests.compactMap { $0.url?.host() }).count == 2 }
        model.setVisible(false)
    }

    @Test func reloadsOnlyWhenOld() async throws {
        let transport = FakeTransport(todoist(todoistTask("a")))
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 1 }
        clock.now += 299
        model.setVisible(false)
        model.setVisible(true)
        #expect(model.loading.isEmpty)
        clock.now += 1
        model.setVisible(false)
        model.setVisible(true)
        try await eventually("loaded again") { model.loading.isEmpty && transport.requests.count == 4 }
        model.setVisible(false)
    }

    @Test func connectionChangesReloadAndDisconnectClears() async throws {
        let connections = connections()
        let model = model(connections, FakeReminders(access: .notAsked), FakeTransport(todoist(todoistTask("a"))))
        model.start()
        model.setVisible(true)
        #expect(model.phase == .unconnected)
        try? connections.connect(.todoist, token: "secret")
        try await eventually("loaded") { model.items.count == 1 }
        try connections.disconnect(.todoist)
        try await eventually("cleared") { model.phase == .unconnected && model.items.isEmpty }
        model.stop()
    }

    @Test func oneFailureLeavesTheOthers() async throws {
        let transport = FakeTransport { _ in .init(status: 401) }
        let model = model(connections(.todoist), FakeReminders([reminder("a")]), transport)
        model.setVisible(true)
        try await eventually("settled") { model.items.count == 1 && model.problems.count == 1 }
        #expect(model.phase == .ready)
        #expect(model.problems[0].text == "Todoist refused the token. Replace it in Connections.")
        #expect(model.problems[0].needsToken)
        transport.respond(todoist(todoistTask("b")))
        model.retry(.todoist)
        try await eventually("recovered") { model.items.count == 2 && model.problems.isEmpty }
        model.setVisible(false)
    }

    @Test func everythingFailing() async throws {
        let model = model(connections(.todoist), FakeReminders(access: .denied), FakeTransport { _ in .init(error: URLError(.notConnectedToInternet)) })
        model.setVisible(true)
        try await eventually("failed") { model.phase == .failed }
        #expect(model.problems.map(\.text) == ["Could not reach Todoist."])
        model.setVisible(false)
    }

    @Test func rateLimitStopsRequestsUntilItEnds() async throws {
        clock.now = Date()
        let transport = FakeTransport { _ in .init(status: 429, headers: ["Retry-After": "120"]) }
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        try await eventually("limited") { model.problems.count == 1 }
        #expect(model.problems[0].canRetry == false)
        model.retry(.todoist)
        #expect(model.loading.isEmpty)
        clock.now = Date() + 125
        transport.respond(todoist())
        model.retry(.todoist)
        try await eventually("recovered") { model.problems.isEmpty }
        model.setVisible(false)
    }

    @Test func tickedRowsLeaveAfterAMoment() async throws {
        let reminders = FakeReminders([reminder("a"), reminder("b")])
        let model = model(connections(), reminders)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 2 }
        model.toggle(model.items[0])
        #expect(model.items.count == 2)
        #expect(model.openItems.map(\.key) == ["b"])
        try await eventually("sent at once") { reminders.writes == ["complete a"] }
        try await eventually("left") { gate.release(); return model.items.map(\.key) == ["b"] }
        try await eventually("undo over") { gate.release(); return !model.canUndo }
        #expect(model.openItems.map(\.key) == ["b"])
        model.setVisible(false)
    }

    @Test func movingSaysSoAndCanBeTakenBack() async throws {
        let reminders = FakeReminders([reminder("a", .time(at(10, 9))), reminder("b")])
        let model = model(connections(), reminders)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 2 }
        let a = try #require(model.items.first { $0.key == "a" })
        #expect(model.days(for: a).count == 8 && model.days(for: model.items.first { $0.key == "b" }!).first?.name == "Tomorrow")
        model.move(a, to: at(12))
        #expect(model.items.map(\.key) == ["b"] && model.note == nil)
        try await eventually("said") { model.note?.text == "Moved to tomorrow" }
        model.undoMove()
        try await eventually("back") { model.note?.text == "Moved back" }
        #expect(model.items.first { $0.key == "a" }?.due == a.due && model.note?.moves.isEmpty == true)
        model.move(a, to: at(11))
        try await eventually("today") { model.note?.text == "Moved to today, at any time" }
        #expect(model.items.count == 2)
        #expect(reminders.writes.count == 3)
        model.setVisible(false)
    }

    @Test func aTaskOnItsWayDoesNotComeBackWithTheOneBeforeIt() async throws {
        let reminders = FakeReminders([reminder("a"), reminder("b"), reminder("c")])
        let model = model(connections(), reminders), held = Gate()
        reminders.hold = ("b", held)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 3 }
        for key in ["a", "b"] { model.move(try #require(model.items.first { $0.key == key }), to: at(12)) }
        try await eventually("both sent") { reminders.writes.count == 2 }
        // Time for a list that is read too early to arrive.
        for _ in 0..<30 {
            #expect(model.items.map(\.key) == ["c"])
            try await Task.sleep(for: .milliseconds(10))
        }
        held.release()
        try await eventually("read again") { reminders.all.last == "today" }
        #expect(model.items.map(\.key) == ["c"])
        model.setVisible(false)
    }

    @Test func severalTasksMoveTogetherAndComeBackTogether() async throws {
        var daily = reminder("daily")
        daily.isRepeating = true
        let reminders = FakeReminders([reminder("old", .day(at(9))), reminder("late", .time(at(10, 9))), reminder("call", .time(at(11, 15))), daily])
        let model = model(connections(), reminders)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 4 }
        #expect(model.sweeps.map(\.name) == ["Move 2 from earlier days to today", "Move 3 to tomorrow"])
        model.move(model.sweeps[0].items, to: model.sweeps[0].day)
        try await eventually("today") { model.note?.text == "Moved 2 to today, 1 at any time" }
        #expect(model.items.count == 4 && !model.items.contains(where: model.isOverdue))
        model.undoMove()
        try await eventually("back") { model.note?.text == "Moved back" }
        #expect(model.items.filter(model.isOverdue).map(\.key).sorted() == ["late", "old"])
        model.move(model.sweeps[1].items, to: model.sweeps[1].day)
        #expect(model.items.map(\.key) == ["daily"] && model.sweeps.isEmpty)
        try await eventually("tomorrow") { model.note?.text == "Moved 3 to tomorrow" }
        #expect(reminders.writes.filter { $0.hasPrefix("move") }.count == 7)
        model.setVisible(false)
    }

    @Test func whatCouldNotMoveStaysAndTheRestCanComeBack() async throws {
        let model = model(connections(.todoist), FakeReminders([reminder("a")], moveFails: true),
                          FakeTransport { addCommand($0) == nil ? todoist(todoistTask("b"))($0) : .init(body: #"{"sync_status":{"\#(addCommand($0)!.uuid)":"ok"}}"#) })
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 2 }
        model.move(model.items, to: at(12))
        try await eventually("said") { model.note?.text.hasPrefix("Could not move 1 of 2.") == true }
        #expect(model.items.contains { $0.key == "a" } && model.note?.moves.map(\.after.key) == ["b"])
        model.setVisible(false)
    }

    /// Each request can take fifteen seconds to give up.
    @Test func aServiceThatIsGoneIsAskedOnceForTheWholeMove() async throws {
        let transport = FakeTransport(todoist(todoistTask("a"), todoistTask("b"), todoistTask("c")))
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 3 }
        transport.respond { _ in .init(error: URLError(.timedOut)) }
        model.move(model.items, to: at(12))
        try await eventually("said") { model.note?.text == "Could not move 3 of 3. Could not reach Todoist." }
        let asked = transport.requests.map { $0.url!.path() }
        #expect(asked.filter { ["a", "b", "c"].contains($0.split(separator: "/").last ?? "") }.count == 1 && !asked.contains { $0.hasSuffix("/sync") })
        #expect(model.items.count == 3)
        model.setVisible(false)
    }

    @Test func anUndoThatDidNotArriveCanBePressedAgain() async throws {
        let reminders = FakeReminders([reminder("a"), reminder("b")]), model = model(connections(), reminders)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 2 }
        model.move(model.items, to: at(12))
        try await eventually("moved") { model.note?.text == "Moved 2 to tomorrow" }
        reminders.moveFails = true
        model.undoMove()
        try await eventually("said") { model.note?.text.hasPrefix("Could not move 2 of 2 back.") == true }
        #expect(model.items.isEmpty)
        reminders.moveFails = false
        model.undoMove()
        try await eventually("back") { model.note?.text == "Moved back" }
        #expect(model.items.map(\.key).sorted() == ["a", "b"] && model.items.allSatisfy { $0.due == .day(at(11)) })
        model.setVisible(false)
    }

    @Test func aReadOnlyListOffersNoOtherDay() async throws {
        let shared = TaskPlace(source: .reminders, key: "shared", title: "Shared", acceptsTasks: false)
        let model = model(connections(), FakeReminders([reminder("a"), reminder("b", in: shared)], places: [home, shared]))
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 2 }
        #expect(model.items.map(model.canMove) == [true, false])
        model.setVisible(false)
    }

    @Test func aFailedMoveComesBack() async throws {
        let reminders = FakeReminders([reminder("a")], moveFails: true)
        let model = model(connections(), reminders)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 1 }
        model.move(model.items[0], to: at(13))
        #expect(model.items.isEmpty)
        try await eventually("failed") { model.note?.isFailure == true }
        #expect(model.items.map(\.due) == [.day(at(11))] && model.note?.moves.isEmpty == true)
        model.setVisible(false)
    }

    @Test func undoReopensTheTask() async throws {
        let reminders = FakeReminders([reminder("a")])
        let model = model(connections(), reminders)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 1 }
        model.toggle(model.items[0])
        try await eventually("left") { gate.release(); return model.items.isEmpty }
        #expect(model.canUndo)
        model.undoLast()
        #expect(model.openItems.map(\.key) == ["a"])
        #expect(!model.canUndo)
        try await eventually("reopened") { reminders.writes == ["complete a", "undo a"] }
        model.setVisible(false)
    }

    @Test func repeatingTasksWaitForUndo() async throws {
        let reminders = FakeReminders([reminder("daily", repeating: true)])
        let model = model(connections(), reminders)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 1 }
        model.toggle(model.items[0])
        model.toggle(model.items[0])
        #expect(model.openItems.count == 1)
        model.toggle(model.items[0])
        model.setVisible(false)
        try await eventually("sent on closing") { reminders.writes == ["complete daily"] }
    }

    @Test func failedTickComesBack() async throws {
        let model = model(connections(), FakeReminders([reminder("a")], completeFails: true))
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 1 }
        model.toggle(model.items[0])
        try await eventually("returned") { model.openItems.count == 1 && model.note != nil }
        #expect(model.note == .init(text: "Reminders no longer has this task.", isFailure: true))
        model.setVisible(false)
    }

    @Test func addingKeepsTheTextWhenItFails() async throws {
        let transport = FakeTransport(todoist())
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        try await eventually("loaded") { model.phase == .ready }
        transport.respond { $0.httpMethod == "POST" ? .init(status: 500) : todoist()($0) }
        model.entryText = "Call Maya tomorrow"
        #expect(model.draft == TaskDraft(title: "Call Maya", due: .day(at(12))))
        model.add()
        #expect(model.entryText.isEmpty)
        try await eventually("text is back") { model.entryText == "Call Maya tomorrow" }
        #expect(model.note?.isFailure == true)
        transport.respond(todoist())
        model.add()
        try await eventually("added") { model.note == .init(text: "Added for tomorrow", isFailure: false) }
        model.setVisible(false)
    }

    @Test func aFailedTaskIsKeptWhileAnotherIsTyped() async throws {
        let transport = FakeTransport(todoist())
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        try await eventually("loaded") { model.phase == .ready }
        transport.respond { $0.httpMethod == "POST" ? .init(status: 500) : todoist()($0) }
        model.entryText = "Call Maya"
        model.add()
        model.entryText = "Pay rent"
        try await eventually("failed") { model.note?.isFailure == true }
        #expect(model.entryText == "Pay rent")
        transport.respond(todoist())
        model.add()
        #expect(model.entryText == "Call Maya")
        model.add()
        #expect(model.entryText.isEmpty)
        model.setVisible(false)
    }

    @Test func aRetryIsTheSameTaskAndAnEditIsNot() async throws {
        let transport = FakeTransport(todoist())
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        try await eventually("loaded") { model.phase == .ready }
        transport.respond { addCommand($0) == nil ? todoist()($0) : .init(error: URLError(.timedOut)) }
        for text in ["Pay rent", "Pay rent", "Pay rent tomorrow"] {
            model.entryText = text
            model.add()
            try await eventually("back") { model.entryText == text }
        }
        let ids = transport.requests.compactMap(addCommand).map(\.uuid)
        #expect(ids.count == 3 && ids[0] == ids[1] && ids[1] != ids[2])
        model.setVisible(false)
    }

    @Test func searchAddsWithoutTouchingWhatIsHalfTyped() async throws {
        let transport = FakeTransport(todoist())
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.entryText = "Call Ma"
        model.add("Buy milk")
        #expect(model.entryText == "Call Ma" && model.note != nil, "No list is known yet, so it waits")
        model.setVisible(true)
        try await eventually("loaded") { model.phase == .ready }
        model.add("Buy bread")
        try await eventually("sent") { transport.requests.compactMap(addCommand).map(\.args.content) == ["Buy bread"] }
        #expect(model.entryText == "Call Ma")
        model.add()
        #expect(model.entryText == "Buy milk")
        model.setVisible(false)
    }

    @Test func quittingKeepsWhatWasNotSent() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-tasks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let transport = FakeTransport(todoist())
        func open() -> TasksModel {
            let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport, folder: folder)
            model.start()
            model.setVisible(true)
            return model
        }
        let first = open()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try await eventually("loaded") { first.phase == .ready }
        transport.respond { addCommand($0) == nil ? todoist()($0) : .init(error: URLError(.timedOut)) }
        first.entryText = "Pay rent"
        first.add()
        first.entryText = "Call Ma"
        #expect(first.prepareToQuit())
        await first.settle(within: .seconds(5))

        let second = open()
        #expect(second.entryText == "Call Ma")
        try await eventually("loaded") { second.phase == .ready }
        transport.respond(todoist())
        second.add()
        #expect(second.entryText == "Pay rent")
        second.add()
        try await eventually("sent") { transport.requests.compactMap(addCommand).count == 3 }
        let tries = transport.requests.compactMap(addCommand).filter { $0.args.content == "Pay rent" }
        #expect(tries.count == 2 && tries[0].uuid == tries[1].uuid)
        try await eventually("confirmed") { !second.prepareToQuit() }

        let third = open()
        #expect(third.entryText.isEmpty)
        [first, second, third].forEach { $0.stop() }
    }

    @Test func quittingSendsARepeatingTaskThatWaitsForUndo() async throws {
        let reminders = FakeReminders([reminder("daily", repeating: true)])
        let model = model(connections(), reminders)
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 1 }
        #expect(!model.prepareToQuit())
        model.toggle(model.items[0])
        #expect(reminders.writes.isEmpty)
        #expect(model.prepareToQuit())
        await model.settle(within: .seconds(5))
        #expect(reminders.writes == ["complete daily"])
        model.setVisible(false)
    }

    @Test func addingWhileHiddenUsesTheDayItIsNow() async throws {
        let transport = FakeTransport(todoist())
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        try await eventually("loaded") { model.phase == .ready }
        model.setVisible(false)
        clock.now = at(13, 9)
        model.entryText = "Call Maya tomorrow"
        model.add()
        func sent() -> String { transport.requests.filter { $0.httpMethod == "POST" }.compactMap { addCommand($0)?.args.due?.date }.joined() }
        try await eventually("sent") { !sent().isEmpty }
        #expect(sent().contains("2026-03-14"))
    }

    @Test func moreTasksThanAreReadIsSaidOnScreen() async throws {
        let transport = FakeTransport { request in
            if request.url!.path().hasSuffix("/projects") { return .init(body: projects) }
            let cursor = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "cursor" }?.value
            let page = Int(cursor ?? "1") ?? 1
            return .init(body: todoistPage([todoistTask(String(page))], next: String(page + 1)))
        }
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        defer { model.setVisible(false) }
        try await eventually("loaded") { model.items.count == 5 }
        #expect(model.problems.map(\.text) == ["Todoist has more than these 5 tasks. The rest is only there."])
        #expect(model.problems.allSatisfy { !$0.canRetry && !$0.needsToken } && model.phase == .ready)
    }

    @Test func anOpenListIsReadAgainOnceItIsOld() async throws {
        let transport = FakeTransport(todoist(todoistTask("a")))
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        defer { model.setVisible(false) }
        try await eventually("loaded") { model.items.map(\.key) == ["a"] }
        transport.respond(todoist(todoistTask("b")))
        clock.now += TasksModel.freshness
        model.tick()
        try await eventually("read again") { model.items.map(\.key) == ["b"] }
    }

    @Test func listsAreReadAgainAfterMidnight() async throws {
        let transport = FakeTransport(todoist())
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        try await eventually("loaded") { model.loading.isEmpty && model.phase == .ready }
        let before = transport.requests.count
        model.tick()
        #expect(model.loading.isEmpty)
        clock.now = at(12, 0)
        model.tick()
        #expect(model.loading == [.todoist])
        try await eventually("read again") { transport.requests.count > before }
        model.setVisible(false)
    }

    @Test func demoHasNoSideEffects() async {
        let transport = FakeTransport { _ in .init() }
        let model = model(connections(.todoist), FakeReminders(), transport)
        model.loadDemo()
        model.setVisible(true)
        model.toggle(model.items[0])
        model.entryText = "Hello"
        model.add()
        #expect(model.loading.isEmpty)
        #expect(model.entryText == "Hello")
        #expect(transport.requests.isEmpty)
        #expect(model.items.map(\.key).first == "Renew passport")
        model.undoLast()
        #expect(model.openItems.count == 7)
    }

    @Test func closedNotchWorksOnlyWhenAsked() async throws {
        let preferences = Preferences(defaults: nil)
        let reminders = FakeReminders([reminder("Send invoice to Northwind", .time(at(11, 14))), reminder("b")])
        let model = model(connections(), reminders, FakeTransport(todoist()), preferences)
        model.start()
        #expect(model.loading.isEmpty)
        preferences.values.compactOrder = [.tasks]
        try await eventually("loads while closed") { model.compact?.text == "2" }
        #expect(model.compact?.leading == nil)
        preferences.values.tasksOptions.closed = .next
        #expect(model.compact?.leading == "Send invoice")
        #expect(model.compact?.text.contains("00") == true)
        preferences.values.tasksOptions.hiddenPlaces = [home.id]
        #expect(model.compact == nil)
        model.stop()
        #expect(model.loading.isEmpty)
    }

    @Test func optionsChangeWhatShows() async throws {
        let preferences = Preferences(defaults: nil)
        let reminders = FakeReminders([reminder("a"), reminder("b", in: errands)], done: [reminder("old")])
        let model = model(connections(), reminders, FakeTransport(todoist()), preferences)
        model.start()
        model.setVisible(true)
        try await eventually("loaded") { model.items.count == 2 }
        #expect(model.groups.map(\.title) == [nil])
        preferences.values.tasksOptions.grouping = .list
        #expect(model.groups.map(\.title) == ["Home", "Errands"])
        preferences.values.tasksOptions.hiddenPlaces = [errands.id]
        #expect(model.openItems.map(\.key) == ["a"])
        #expect(model.destinations == [home])
        preferences.values.tasksOptions.showsDone = true
        try await eventually("reads finished tasks") { model.doneItems.map(\.key) == ["old"] }
        #expect(model.groups.last?.title == "Done today")
        model.toggle(model.doneItems[0])
        #expect(model.openItems.map(\.key) == ["a", "old"])
        try await eventually("reopened") { reminders.writes == ["undo old"] }
        model.stop()
    }

    @Test func tasksAheadAndWithoutADateHaveAPlace() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.compactOrder = [.tasks]
        let reminders = FakeReminders([reminder("today"), reminder("someday", nil), reminder("friday", .day(at(13))), reminder("in a week", .day(at(18))), reminder("far", .day(at(19)))])
        let model = model(connections(), reminders, FakeTransport(todoist()), preferences)
        model.start()
        model.setVisible(true)
        defer { model.stop() }
        try await eventually("today first") { model.items.map(\.key) == ["today"] && model.groups.flatMap(\.items).map(\.key) == ["today"] }
        model.lookAhead(true)
        try await eventually("read ahead") { model.groups.flatMap(\.items).map(\.key) == ["friday", "in a week", "someday"] }
        #expect(model.groups.map(\.title) == [nil, "No date"])
        #expect(model.items.map(\.key) == ["today"] && model.compact?.text == "1")

        model.toggle(model.groups[1].items[0])
        try await eventually("ticked and gone") { gate.release(); return reminders.writes == ["complete someday"] && model.groups.map(\.title) == [nil] }
        model.undoLast()
        try await eventually("taken back") { reminders.writes.last == "undo someday" && model.loading.isEmpty }
        #expect(model.groups.map(\.title) == [nil, "No date"] && model.items.map(\.key) == ["today"])

        model.move(model.groups[0].items[0], to: noon)
        #expect(model.items.map(\.key).contains("friday") && model.groups.flatMap(\.items).map(\.key) == ["in a week", "someday"])
        try await eventually("arrived") { reminders.writes.contains("move friday to Today") && model.loading.isEmpty }

        model.setVisible(false)
        model.setVisible(true)
        #expect(!model.looksAhead && model.items.count == 2)
    }

    @Test func aRepeatingTaskAheadCanBeTickedAfterTodaysOne() async throws {
        let reminders = FakeReminders([reminder("water", .day(at(12)), repeating: true)], done: [reminder("water", repeating: true)])
        let preferences = Preferences(defaults: nil)
        preferences.values.tasksOptions.showsDone = true
        let model = model(connections(), reminders, FakeTransport(todoist()), preferences)
        model.setVisible(true)
        defer { model.setVisible(false) }
        model.lookAhead(true)
        try await eventually("read") { model.groups.flatMap(\.items).count == 1 }
        model.toggle(model.groups[0].items[0])
        #expect(model.canUndo)
    }

    @Test func newTasksGoWhereChosen() async throws {
        let preferences = Preferences(defaults: nil)
        let reminders = FakeReminders()
        let model = model(connections(.todoist), reminders, FakeTransport(todoist()), preferences)
        model.setVisible(true)
        try await eventually("loaded") { model.places.count == 4 }
        #expect(model.destinations.map(\.title) == ["Home", "Errands", "Inbox"])
        #expect(model.destination == home)
        preferences.values.tasksOptions.destination = errands.id
        preferences.values.tasksOptions.defaultDue = .none
        model.entryText = "Buy stamps"
        #expect(model.draft == TaskDraft(title: "Buy stamps", due: nil))
        preferences.values.tasksOptions.defaultDue = .tomorrow
        #expect(model.draft.due == .day(at(12)))
        model.add()
        try await eventually("added") { reminders.writes == ["add Buy stamps to Errands"] }
        preferences.values.tasksOptions.hiddenPlaces = [errands.id]
        #expect(model.destination == home)
        model.setVisible(false)
    }
}
