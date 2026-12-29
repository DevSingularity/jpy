import Foundation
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

private actor FakeReminders: RemindersProvider {
    nonisolated let id = ConnectorID.reminders
    nonisolated let access: RemindersAccess
    private var open: [TaskItem]
    private(set) var log: [String] = []
    private var completeFails: Bool

    init(_ open: [TaskItem] = [], access: RemindersAccess = .granted, completeFails: Bool = false) {
        self.open = open
        self.access = access
        self.completeFails = completeFails
    }

    func requestAccess() { log.append("ask") }
    func today(now: Date, calendar: Calendar) -> TaskList {
        log.append("today")
        return TaskList(items: open, destinations: [.init(source: .reminders)])
    }
    func complete(_ item: TaskItem) throws {
        log.append("complete \(item.key)")
        if completeFails { throw TaskFailure.notFound }
        open.removeAll { $0.id == item.id }
    }
    func undoComplete(_ item: TaskItem) {
        log.append("undo \(item.key)")
        open.append(item)
    }
    func add(_ draft: TaskDraft, to destination: TaskDestination, calendar: Calendar) { log.append("add \(draft.title)") }
    var writes: [String] { log.filter { $0 != "today" } }
}

/// Holds every wait until the test lets it end.
private actor Gate {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async { await withCheckedContinuation { waiting.append($0) } }
    func release() {
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private func reminder(_ key: String, _ due: TaskDue? = .day(at(11)), repeating: Bool = false) -> TaskItem {
    TaskItem(source: .reminders, key: key, title: key, due: due, isRepeating: repeating)
}

private func todoistPage(_ tasks: [String], next: String? = nil) -> String {
    #"{"results":[\#(tasks.joined(separator: ","))],"next_cursor":\#(next.map { "\"\($0)\"" } ?? "null")}"#
}

private func todoistTask(_ id: String, _ content: String = "Task", date: String? = "2026-03-11", priority: Int = 1, recurring: Bool = false) -> String {
    let due = date.map { #"{"date":"\#($0)","timezone":null,"string":"x","lang":"en","is_recurring":\#(recurring)}"# } ?? "null"
    return #"{"id":"\#(id)","content":"\#(content)","priority":\#(priority),"due":\#(due),"checked":false}"#
}

private let linearPage = """
{"data":{"viewer":{"id":"me","teams":{"nodes":[{"id":"t1","name":"Engineering"},{"id":"t2","name":"Design"}]},
"assignedIssues":{"nodes":[{"id":"i1","identifier":"ENG-1","title":"Fix it","url":"https://linear.app/acme/issue/ENG-1/fix-it","dueDate":"2026-03-10",
"priority":1,"state":{"id":"doing"},"team":{"states":{"nodes":[{"id":"shipped","position":9},{"id":"done","position":2}]}}},
{"id":"i2","identifier":"ENG-2","title":"Odd link","url":"https://example.com/x","dueDate":null,"priority":0,"state":{"id":"doing"},"team":{"states":{"nodes":[]}}}],
"pageInfo":{"hasNextPage":false,"endCursor":null}}}}}
"""

@Suite struct TaskClientTests {
    @Test func todoistReadsEveryPage() async throws {
        let transport = FakeTransport { request in
            request.url!.query()!.contains("cursor=next.1")
                ? .init(body: todoistPage([todoistTask("b"), todoistTask("c", "Read [the plan](https://x.y) **now**", date: "2026-03-11T14:30:00.000000", priority: 4)]))
                : .init(body: todoistPage([todoistTask("a", date: "2026-03-11T18:00:00Z", recurring: true), todoistTask("b")], next: "next.1"))
        }
        let items = try await TodoistSource(token: "secret", transport: transport).today(now: noon, calendar: newYork).items
        #expect(items.map(\.key) == ["a", "b", "c"])
        #expect(items[0].due == .time(at(11, 14)))
        #expect(items[0].isRepeating)
        #expect(items[1].due == .day(at(11)))
        #expect(items[1].priority == .none)
        #expect(items[2].title == "Read the plan now")
        #expect(items[2].due == .time(at(11, 14, 30)))
        #expect(items[2].priority == .urgent)
        let first = transport.requests[0]
        #expect(first.url?.host() == "api.todoist.com")
        #expect(URLComponents(url: first.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "(today | overdue) & !assigned to: others")
    }

    @Test func tokensStayInTheHeaderOfTheirOwnHost() async throws {
        let transport = FakeTransport { .init(body: $0.url!.host() == "api.linear.app" ? linearPage : todoistPage([])) }
        _ = try await TodoistSource(token: "secret", transport: transport).today(now: noon, calendar: newYork)
        _ = try await LinearSource(token: "secret", transport: transport).today(now: noon, calendar: newYork)
        let requests = transport.requests
        #expect(requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer secret", "secret"])
        for request in requests {
            #expect(request.url?.scheme == "https")
            #expect(request.url?.absoluteString.contains("secret") == false)
            #expect(String(data: request.httpBody ?? Data(), encoding: .utf8)?.contains("secret") == false)
        }
    }

    @Test func linearDecodesIssuesAndTeams() async throws {
        let list = try await LinearSource(token: "k", transport: FakeTransport { _ in .init(body: linearPage) }).today(now: noon, calendar: newYork)
        #expect(list.destinations.map(\.title) == ["Linear, Engineering", "Linear, Design"])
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
            do { _ = try await LinearSource(token: "k", transport: transport).today(now: noon, calendar: newYork) } catch { return TaskFailure(error) }
            return nil
        }
        #expect(await failure("AUTHENTICATION_ERROR") == .refused)
        #expect(await failure("SOMETHING") == .unreadable)
        if case .rateLimited = await failure("RATELIMITED") {} else { Issue.record("Expected a rate limit") }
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
        let transport = FakeTransport { _ in .init() }
        let source = TodoistSource(token: "t", transport: transport)
        try await source.add(.init(title: "A", due: .day(at(12))), to: .init(source: .todoist), calendar: newYork)
        try await source.add(.init(title: "B", due: .time(at(12, 17))), to: .init(source: .todoist), calendar: newYork)
        let bodies = try transport.requests.map { try JSONDecoder().decode([String: String].self, from: $0.httpBody!) }
        #expect(bodies == [["content": "A", "due_date": "2026-03-12"], ["content": "B", "due_string": "2026-03-12 17:00", "due_lang": "en"]])
    }

    @Test(arguments: [(401, TaskFailure.refused), (403, .forbidden), (404, .notFound), (302, .server(status: 302)), (503, .server(status: 503))])
    func statusCodes(status: Int, expected: TaskFailure) async {
        let source = TodoistSource(token: "t", transport: FakeTransport { _ in .init(status: status, body: "t") })
        await #expect(throws: expected) { try await source.today(now: noon, calendar: newYork) }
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
                       _ transport: FakeTransport = FakeTransport { _ in .init(body: todoistPage([])) }) -> TasksModel {
        TasksModel(connections: connections, reminders: reminders, transport: transport, calendar: newYork,
                   clock: { [clock] in clock.now }, pause: { [gate] _ in await gate.wait() })
    }

    private func until(_ what: Comment, _ condition: () async -> Bool) async {
        for _ in 0..<2000 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
        Issue.record(what)
    }

    @Test func nothingHappensUntilShown() async {
        let transport = FakeTransport { _ in .init(body: todoistPage([])) }
        let connections = connections(.todoist)
        let model = model(connections, FakeReminders(access: .notAsked), transport)
        model.start()
        try? connections.connect(.linear, token: "other")
        try? await Task.sleep(for: .milliseconds(20))
        #expect(transport.requests.isEmpty)
        #expect(model.compact == nil)
        model.setVisible(true)
        await until("loads when shown") { transport.requests.count == 2 }
        model.setVisible(false)
    }

    @Test func reloadsOnlyWhenOld() async {
        let transport = FakeTransport { _ in .init(body: todoistPage([todoistTask("a")])) }
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        await until("loaded") { model.items.count == 1 }
        clock.now += 299
        model.setVisible(false)
        model.setVisible(true)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(transport.requests.count == 1)
        clock.now += 1
        model.setVisible(false)
        model.setVisible(true)
        await until("loaded again") { transport.requests.count == 2 }
        model.setVisible(false)
    }

    @Test func connectionChangesReloadAndDisconnectClears() async {
        let connections = connections()
        let model = model(connections, FakeReminders(access: .notAsked), FakeTransport { _ in .init(body: todoistPage([todoistTask("a")])) })
        model.start()
        model.setVisible(true)
        #expect(model.phase == .unconnected)
        try? connections.connect(.todoist, token: "secret")
        await until("loaded") { model.items.count == 1 }
        connections.disconnect(.todoist)
        await until("cleared") { model.phase == .unconnected && model.items.isEmpty }
        model.stop()
    }

    @Test func oneFailureLeavesTheOthers() async {
        let transport = FakeTransport { _ in .init(status: 401) }
        let model = model(connections(.todoist), FakeReminders([reminder("a")]), transport)
        model.setVisible(true)
        await until("settled") { model.items.count == 1 && model.problems.count == 1 }
        #expect(model.phase == .ready)
        #expect(model.problems[0].text == "Todoist refused the token. Replace it in Connections.")
        transport.respond { _ in .init(body: todoistPage([todoistTask("b")])) }
        model.retry(.todoist)
        await until("recovered") { model.items.count == 2 && model.problems.isEmpty }
        model.setVisible(false)
    }

    @Test func everythingFailing() async {
        let model = model(connections(.todoist), FakeReminders(access: .denied), FakeTransport { _ in .init(error: URLError(.notConnectedToInternet)) })
        model.setVisible(true)
        await until("failed") { model.phase == .failed }
        #expect(model.problems.map(\.text) == ["Could not reach Todoist."])
        model.setVisible(false)
    }

    @Test func rateLimitStopsRequestsUntilItEnds() async {
        clock.now = Date()
        let transport = FakeTransport { _ in .init(status: 429, headers: ["Retry-After": "120"]) }
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        await until("limited") { model.problems.count == 1 }
        #expect(model.problems[0].canRetry == false)
        model.retry(.todoist)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(transport.requests.count == 1)
        clock.now += 125
        transport.respond { _ in .init(body: todoistPage([])) }
        model.retry(.todoist)
        await until("recovered") { model.problems.isEmpty }
        model.setVisible(false)
    }

    @Test func tickedRowsLeaveAfterAMoment() async {
        let reminders = FakeReminders([reminder("a"), reminder("b")])
        let model = model(connections(), reminders)
        model.setVisible(true)
        await until("loaded") { model.items.count == 2 }
        model.toggle(model.items[0])
        #expect(model.items.count == 2)
        #expect(model.openItems.map(\.key) == ["b"])
        await until("sent at once") { await reminders.writes == ["complete a"] }
        await until("left") { await gate.release(); return model.items.map(\.key) == ["b"] }
        await until("undo over") { await gate.release(); return !model.canUndo }
        #expect(model.openItems.map(\.key) == ["b"])
        model.setVisible(false)
    }

    @Test func undoReopensTheTask() async {
        let reminders = FakeReminders([reminder("a")])
        let model = model(connections(), reminders)
        model.setVisible(true)
        await until("loaded") { model.items.count == 1 }
        model.toggle(model.items[0])
        await until("left") { await gate.release(); return model.items.isEmpty }
        #expect(model.canUndo)
        model.undoLast()
        #expect(model.openItems.map(\.key) == ["a"])
        #expect(!model.canUndo)
        await until("reopened") { await reminders.writes == ["complete a", "undo a"] }
        model.setVisible(false)
    }

    @Test func repeatingTasksWaitForUndo() async {
        let reminders = FakeReminders([reminder("daily", repeating: true)])
        let model = model(connections(), reminders)
        model.setVisible(true)
        await until("loaded") { model.items.count == 1 }
        model.toggle(model.items[0])
        model.toggle(model.items[0])
        try? await Task.sleep(for: .milliseconds(20))
        #expect(await reminders.writes.isEmpty)
        #expect(model.openItems.count == 1)
        model.toggle(model.items[0])
        model.setVisible(false)
        await until("sent on closing") { await reminders.writes == ["complete daily"] }
    }

    @Test func failedTickComesBack() async {
        let model = model(connections(), FakeReminders([reminder("a")], completeFails: true))
        model.setVisible(true)
        await until("loaded") { model.items.count == 1 }
        model.toggle(model.items[0])
        await until("returned") { model.openItems.count == 1 && model.note != nil }
        #expect(model.note == .init(text: "Reminders no longer has this task.", isFailure: true))
        model.setVisible(false)
    }

    @Test func addingKeepsTheTextWhenItFails() async {
        let transport = FakeTransport { _ in .init(body: todoistPage([])) }
        let model = model(connections(.todoist), FakeReminders(access: .notAsked), transport)
        model.setVisible(true)
        await until("loaded") { model.phase == .ready }
        transport.respond { $0.httpMethod == "POST" ? .init(status: 500) : .init(body: todoistPage([])) }
        model.entryText = "Call Maya tomorrow"
        #expect(model.draft == TaskDraft(title: "Call Maya", due: .day(at(12))))
        model.add()
        #expect(model.entryText.isEmpty)
        await until("text is back") { model.entryText == "Call Maya tomorrow" }
        #expect(model.note?.isFailure == true)
        transport.respond { _ in .init(body: todoistPage([])) }
        model.add()
        await until("added") { model.note == .init(text: "Added for tomorrow", isFailure: false) }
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
        try? await Task.sleep(for: .milliseconds(20))
        #expect(transport.requests.isEmpty)
        #expect(model.items.map(\.key).first == "Renew passport")
        model.undoLast()
        #expect(model.openItems.count == 7)
    }
}
