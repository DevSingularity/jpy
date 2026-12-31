import Foundation
import Testing
@testable import JPYKit

private let berlin: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
}()

/// March 2026, one hour ahead of UTC. The 11th is a Wednesday.
private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    berlin.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
}

private let query = TaskQuery(now: at(11, 12), calendar: berlin)

/// Answers as in TickTick's documentation. Nobody has compared them with a real account.
private final class TickTickFixture: TaskTransport, @unchecked Sendable {
    struct Asked {
        var method, path: String
        var body: [String: Any]
    }

    private let answers: [(path: String, body: String)]
    private let status: Int
    private let lock = NSLock()
    private var seen: [URLRequest] = []
    private var requests: [URLRequest] { lock.withLock { seen } }

    init(_ answers: [(String, String)] = [], status: Int = 200) { (self.answers, self.status) = (answers.map { ($0.0, $0.1) }, status) }

    var hosts: [String?] { requests.map { $0.url?.host() } }
    var logins: Set<String?> { Set(requests.map { $0.value(forHTTPHeaderField: "Authorization") }) }
    var asked: [Asked] {
        requests.map { request in
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            return Asked(method: request.httpMethod ?? "", path: request.url?.path() ?? "", body: body)
        }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { seen.append(request) }
        let path = request.url?.path() ?? "", sent = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        // "path body" answers only a request whose body has that in it.
        let answer = answers.first { entry in
            let parts = entry.path.split(separator: " ", maxSplits: 1).map(String.init)
            return path.hasSuffix(parts[0]) && (parts.count == 1 || sent.contains(parts[1]))
        }
        return (Data((answer?.body ?? "[]").utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Retry-After": "30"])!)
    }
}

/// Leaves out what starts outside the range it is asked for, as the documentation says of the real one.
private struct RangeFixture: TaskTransport {
    let starts: [(id: String, start: String, fields: String)]

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let from = body["startDate"] as? String ?? "0", until = body["endDate"] as? String ?? "9"
        let found = request.url?.path().hasSuffix("/task/filter") == true ? starts.filter { from <= $0.start && $0.start <= until } : []
        let answer = list(found.map { task($0.id, #""startDate":"\#($0.start)","dueDate":"\#($0.start)",\#($0.fields)"#) }.joined(separator: ","))
        return (Data(answer.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

private func task(_ id: String, _ fields: String = "", project: String = "p1") -> String {
    // A field of the test takes the place of the usual one.
    let usual = [("content", #""""#), ("priority", "0"), ("status", "0"), ("kind", #""TEXT""#)].filter { !fields.contains("\"\($0.0)\":") }.map { "\"\($0.0)\":\($0.1)" }
    let own = [#""id":"\#(id)","projectId":"\#(project)","sortOrder":-1099511627776,"title":"\#(id)","etag":"x""#]
    return "{\((own + usual + (fields.isEmpty ? [] : [fields])).joined(separator: ","))}"
}

private func list(_ tasks: String...) -> String { "[\(tasks.joined(separator: ","))]" }

private let projects = """
[{"id":"p1","name":"Clients","color":"#F18181","closed":false,"viewMode":"list","permission":"write","kind":"TASK"},{"id":"p2","name":"Read only","permission":"read","kind":"TASK"},
{"id":"p3","name":"Archive","closed":true,"kind":"TASK"},{"id":"p4","name":"Journal","kind":"NOTE"},{"id":"p5","name":"Shared"}]
"""

@Suite struct TickTickTests {
    private func source(_ transport: TickTickFixture) -> TickTickSource { TickTickSource(token: "secret", transport: transport) }

    @Test func readsTodaysTasksAndTheListsTheyAreIn() async throws {
        let transport = TickTickFixture([("/task/filter", list(
            task("whole", #""isAllDay":true,"startDate":"2026-03-10T23:00:00.000+0000","dueDate":"2026-03-10T23:00:00.000+0000","timeZone":"Europe/Berlin","priority":5,"content":" Ring twice \n""#),
            task("timed", #""isAllDay":false,"startDate":"2026-03-11T13:30:00+0000","dueDate":"2026-03-11T13:30:00+0000","timeZone":"Europe/Berlin","priority":3,"repeatFlag":"RRULE:FREQ=DAILY;INTERVAL=1""#, project: "inbox115781412"),
            task("list", #""startDate":"2026-03-09T09:00:00+0000","priority":1,"desc":"Two steps","repeatFlag":"","kind":"CHECKLIST""#))), ("/project", projects)])
        let found = try await source(transport).today(query)
        #expect(found.items.map(\.title) == ["whole", "timed", "list"])
        #expect(found.items.map(\.due) == [.day(at(11)), .time(at(11, 14, 30)), .time(at(9, 10))])
        #expect(found.items.map(\.priority) == [.high, .medium, .low])
        #expect(found.items.map(\.isRepeating) == [false, true, false] && found.items.map(\.canReopen) == [true, false, true])
        #expect(found.items.map(\.note) == ["Ring twice", nil, "Two steps"])
        #expect(found.items.map(\.place) == ["ticktick/p1", "ticktick/inbox", "ticktick/p1"])
        #expect(found.items[0].links.map(\.absoluteString) == ["ticktick://widget.view.task.in.project/p1/whole", "https://ticktick.com/webapp/#p/p1/tasks/whole"])
        #expect(found.places.map(\.title) == ["Inbox", "Clients", "Read only", "Archive", "Shared"] && found.places.map(\.acceptsTasks) == [true, true, false, false, true])
        #expect(found.places[0].isDefault && found.places.allSatisfy(\.keepsTime) && !found.hasMore && found.done.isEmpty)

        let asked = transport.asked, body = try #require(asked.first { $0.path == "/open/v1/task/filter" }?.body)
        #expect(asked.count == 2 && asked.contains { $0.method == "GET" && $0.path == "/open/v1/project" })
        #expect(body["endDate"] as? String == "2026-03-13T00:59:59+0000" && body["startDate"] == nil && body["status"] as? [Int] == [0] && body["kind"] as? [String] == ["TEXT", "CHECKLIST"])
        #expect(transport.hosts.allSatisfy { $0 == "api.ticktick.com" })
        #expect(transport.logins == ["Bearer secret"])
    }

    /// A day is that day everywhere. A time stays the same moment, unless it travels along.
    @Test func daysAndTimesFromAnotherTimeZone() async throws {
        let transport = TickTickFixture([("/task/filter", list(
            task("day", #""isAllDay":true,"startDate":"2026-03-11T04:00:00+0000","dueDate":"2026-03-11T04:00:00+0000","timeZone":"America/New_York""#),
            task("moment", #""startDate":"2026-03-11T13:00:00+0000","dueDate":"2026-03-11T13:00:00+0000","timeZone":"America/New_York""#),
            task("travels", #""isFloating":true,"startDate":"2026-03-11T13:00:00+0000","dueDate":"2026-03-11T13:00:00+0000","timeZone":"America/New_York""#),
            task("trip", #""isAllDay":true,"startDate":"2026-03-09T23:00:00+0000","dueDate":"2026-03-12T23:00:00+0000","timeZone":"Europe/Berlin""#)))])
        #expect(try await source(transport).today(query).items.map(\.due) == [.day(at(11)), .time(at(11, 14)), .time(at(11, 9)), .day(at(12))])
    }

    /// Made in Berlin, read in New York. There the 12th has already begun, here it is still tomorrow.
    @Test func aWholeDayThatIsTomorrowHereIsNotForToday() async throws {
        var newYork = berlin
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let transport = TickTickFixture([(#"/task/filter "startDate""#, "[]"), ("/task/filter", list(
            task("tomorrow", #""isAllDay":true,"startDate":"2026-03-11T23:00:00+0000","dueDate":"2026-03-11T23:00:00+0000","timeZone":"Europe/Berlin""#),
            task("today", #""isAllDay":true,"startDate":"2026-03-10T23:00:00+0000","dueDate":"2026-03-10T23:00:00+0000","timeZone":"Europe/Berlin""#)))])
        var away = TaskQuery(now: at(11, 18), calendar: newYork)
        #expect(try await source(transport).today(away).items.map(\.title) == ["today"])
        away.includesAhead = true
        let found = try await source(transport).today(away)
        #expect(found.items.map(\.title) == ["today", "tomorrow"] && found.items.map(\.isAhead) == [false, true])
    }

    /// At ten in the evening on the clock of the wall, wherever that hangs. When it is ten in Berlin, Tokyo already has the next day.
    @Test func aLateTaskThatTravelsAlongIsThereAfterFlyingEast() async throws {
        var tokyo = berlin
        tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let travels = #""isFloating":true,"timeZone":"Europe/Berlin""#
        let transport = RangeFixture(starts: [("today", "2026-03-11T21:00:00+0000", travels), ("tomorrow", "2026-03-12T21:00:00+0000", travels),
                                              ("in a week", "2026-03-18T21:00:00+0000", travels), ("later", "2026-03-19T21:00:00+0000", travels)])
        var away = TaskQuery(now: at(11, 1), calendar: tokyo)
        #expect(try await TickTickSource(token: "secret", transport: transport).today(away).items.map(\.title) == ["today"])
        away.includesAhead = true
        let found = try await TickTickSource(token: "secret", transport: transport).today(away).items
        #expect(found.map(\.title) == ["today", "tomorrow", "in a week"] && found.map(\.isAhead) == [false, true, true])
    }

    @Test func looksAheadOnlyWhenAsked() async throws {
        let far = task("far", #""startDate":"2026-05-01T09:00:00+0000""#), today = task("today", #""startDate":"2026-03-11T09:00:00+0000""#), friday = task("friday", #""startDate":"2026-03-13T09:00:00+0000""#)
        let transport = TickTickFixture([(#"/task/filter "startDate":"2026-03-13T01:00:00+0000""#, list(friday)), (#"/task/filter "endDate":"2026-03-13T00:59:59+0000""#, list(today)),
                                         ("/task/filter", list(today, friday, far, task("someday")))])
        var ahead = query
        ahead.includesAhead = true
        let found = try await source(transport).today(ahead)
        #expect(found.items.map(\.title) == ["today", "friday", "someday"] && found.items.map(\.isAhead) == [false, true, true])
        #expect(found.includesAhead && !found.hasMoreAhead)
        #expect(transport.asked.filter { $0.path.hasSuffix("/filter") }.contains { $0.body["endDate"] as? String == "2026-03-20T00:59:59+0000" })
    }

    @Test func aFullAnswerSaysThereIsMore() async throws {
        func found(_ count: Int) async throws -> TaskList {
            var ahead = query
            ahead.includesAhead = true
            return try await source(TickTickFixture([("/task/filter", "[\((0..<count).map { task("t\($0)") }.joined(separator: ","))]")])).today(ahead)
        }
        let full = try await found(TickTickSource.answerLimit), less = try await found(TickTickSource.answerLimit - 1)
        #expect(full.hasMore && full.hasMoreAhead)
        #expect(!less.hasMore)
    }

    @Test func whatWasFinishedTodayComesNewestFirst() async throws {
        let transport = TickTickFixture([("/task/completed", list(
            task("early", #""completedTime":"2026-03-11T07:00:00.000+0000","status":2"#),
            task("late", #""completedTime":"2026-03-11T10:00:00.000+0000","status":2"#),
            task("dropped", #""status":-1"#)))])
        var done = query
        done.includesDone = true
        let found = try await source(transport).today(done).done
        #expect(found.map(\.title) == ["late", "early"] && found.allSatisfy(\.canReopen))
        let body = try #require(transport.asked.first { $0.path == "/open/v1/task/completed" }?.body)
        #expect(body["startDate"] as? String == "2026-03-10T23:00:00+0000" && body["endDate"] as? String == "2026-03-11T22:59:59+0000")
    }

    @Test func ticksOffAndTakesItBack() async throws {
        let transport = TickTickFixture([("/task/filter", list(task("a", project: "inbox42")))])
        let service = source(transport), item = try #require(try await service.today(query).items.first)
        try await service.complete(item)
        try await service.undoComplete(item)
        let sent = transport.asked.suffix(2)
        #expect(sent.map(\.method) == ["POST", "POST"] && sent.map(\.path) == ["/open/v1/project/inbox42/task/a/complete", "/open/v1/task/a"])
        #expect(sent.last?.body as? [String: AnyHashable] == ["id": "a", "projectId": "inbox42", "status": 0])
    }

    private func moved(_ fields: String, to due: TaskDue) async throws -> [String: AnyHashable]? {
        let transport = TickTickFixture([("/project/p1/task/a", task("a", fields))])
        try await source(transport).move(TaskItem(source: .ticktick, key: "p1/a", title: "A"), to: due, calendar: berlin)
        return transport.asked.last?.body as? [String: AnyHashable]
    }

    @Test func movingChangesOnlyTheDateAndKeepsTheLength() async throws {
        let whole = #""isAllDay":true,"startDate":"2026-03-10T23:00:00+0000","dueDate":"2026-03-10T23:00:00+0000","timeZone":"Europe/Berlin""#
        #expect(try await moved(whole, to: .day(at(13))) == ["id": "a", "projectId": "p1", "isAllDay": true, "startDate": "2026-03-12T23:00:00+0000", "dueDate": "2026-03-12T23:00:00+0000"])
        let hour = #""startDate":"2026-03-11T13:00:00+0000","dueDate":"2026-03-11T14:00:00+0000","timeZone":"Europe/Berlin""#
        #expect(try await moved(hour, to: .time(at(12, 15))) == ["id": "a", "projectId": "p1", "isAllDay": false, "startDate": "2026-03-12T13:00:00+0000", "dueDate": "2026-03-12T14:00:00+0000"])
        // The 10th to the 12th, over the night the clocks go forward.
        let trip = #""isAllDay":true,"startDate":"2026-03-09T23:00:00+0000","dueDate":"2026-03-12T23:00:00+0000","timeZone":"Europe/Berlin""#
        #expect(try await moved(trip, to: .day(at(30))) == ["id": "a", "projectId": "p1", "isAllDay": true, "startDate": "2026-03-27T23:00:00+0000", "dueDate": "2026-03-30T22:00:00+0000"])
        let abroad = #""isAllDay":true,"startDate":"2026-03-11T04:00:00+0000","timeZone":"America/New_York""#
        #expect(try await moved(abroad, to: .day(at(13)))?["dueDate"] as? String == "2026-03-13T04:00:00+0000")
        await #expect(throws: TaskFailure.repeats) { try await moved(#""repeatFlag":"RRULE:FREQ=DAILY""#, to: .day(at(12))) }
    }

    /// Moved to today after its time, a task is due at any time. Undo gives back the hour it had, not only when it ends.
    @Test func takingAMoveBackKeepsTheLength() async throws {
        let transport = TickTickFixture([("/task/filter", list(task("a", #""startDate":"2026-03-10T09:00:00+0000","dueDate":"2026-03-10T10:00:00+0000","timeZone":"Europe/Berlin""#))),
                                         ("/project/p1/task/a", task("a", #""isAllDay":true,"startDate":"2026-03-10T23:00:00+0000","dueDate":"2026-03-10T23:00:00+0000","timeZone":"Europe/Berlin""#))])
        let service = source(transport), item = try #require(try await service.today(query).items.first), due = try #require(item.due)
        #expect(due == .time(at(10, 11)))
        var moved = item
        moved.due = due.moved(to: at(11), now: at(11, 12), calendar: berlin)
        #expect(moved.due == .day(at(11)))
        try await service.move(moved, to: due, calendar: berlin)
        let body = transport.asked.last?.body
        #expect(body?["startDate"] as? String == "2026-03-10T09:00:00+0000" && body?["dueDate"] as? String == "2026-03-10T10:00:00+0000")
    }

    @Test func addsWithADayATimeOrNothing() async throws {
        let transport = TickTickFixture(), service = source(transport), inbox = TaskPlace(source: .ticktick, key: "inbox", title: "Inbox")
        try await service.add(TaskDraft(title: "Day", due: .day(at(12))), to: inbox, calendar: berlin)
        try await service.add(TaskDraft(title: "Time", due: .time(at(12, 17))), to: inbox, calendar: berlin)
        try await service.add(TaskDraft(title: "None"), to: inbox, calendar: berlin)
        let sent = transport.asked
        #expect(sent.allSatisfy { $0.method == "POST" && $0.path == "/open/v1/task" })
        let bodies = sent.map { $0.body as? [String: AnyHashable] }
        #expect(bodies[0] == ["title": "Day", "projectId": "inbox", "isAllDay": true, "startDate": "2026-03-11T23:00:00+0000", "dueDate": "2026-03-11T23:00:00+0000", "timeZone": "Europe/Berlin"])
        #expect(bodies[1] == ["title": "Time", "projectId": "inbox", "isAllDay": false, "startDate": "2026-03-12T16:00:00+0000", "dueDate": "2026-03-12T16:00:00+0000", "timeZone": "Europe/Berlin", "reminders": ["TRIGGER:PT0S"]])
        #expect(bodies[2] == ["title": "None", "projectId": "inbox"])
    }

    @Test(arguments: [(404, TaskFailure.noList), (409, .fullList), (401, .refused), (403, .forbidden), (500, .server(status: 500))])
    func addingFailsWithAReason(status: Int, expected: TaskFailure) async {
        await #expect(throws: expected) {
            try await source(TickTickFixture(status: status)).add(TaskDraft(title: "A"), to: TaskPlace(source: .ticktick, key: "p1", title: "P"), calendar: berlin)
        }
        #expect(!expected.text(for: .ticktick).contains("secret"))
    }

    @Test func aPauseItAsksForIsKept() async throws {
        do { _ = try await source(TickTickFixture(status: 429)).today(query) } catch TaskFailure.rateLimited(let until) {
            #expect((20...40).contains(until.timeIntervalSinceNow))
            return
        }
        Issue.record("Expected a rate limit")
    }

    @Test func oddAnswersCostNoMoreThanTheirOwnTask() async throws {
        let transport = TickTickFixture([("/task/filter", list(
            task("a", #""priority":1e300,"startDate":"soon","timeZone":"Nowhere/Here""#),
            #"{"id":"b","title":"Pay\u0000 \u202Ethe\nbill"}"#, #"{"id":"c","title":"\u200B"}"#)),
            ("/project", #"[{"id":"p1","name":"\#(String(repeating: "x", count: 9000))"}]"#)])
        let found = try await source(transport).today(query)
        #expect(found.items.map(\.title) == ["a", "Pay the bill", "Untitled task"] && found.items[0].due == nil && found.items[0].priority == .none)
        #expect(found.items[1].place == "ticktick/inbox")
        #expect(found.places[1].title.count == 200)
        await #expect(throws: (any Error).self) { try await source(TickTickFixture([("/task/filter", "<html>")])).today(query) }
    }

    /// Through the same model as every other service.
    @MainActor @Test func connectingBringsItsTasksIntoTheList() async throws {
        let transport = TickTickFixture([("/task/filter", list(task("Send invoice", #""startDate":"2026-03-11T13:00:00+0000""#))), ("/project", projects)])
        let connections = Connections(store: MemorySecretStore(), defaults: nil)
        let model = TasksModel(connections: connections, reminders: NoReminders(), transport: transport, calendar: berlin, clock: { at(11, 12) }, pause: { _ in try await Task.sleep(for: .seconds(3600)) })
        model.setVisible(true)
        defer { model.setVisible(false) }
        #expect(model.phase == .unconnected)
        model.start()
        try connections.connect(.ticktick, token: "secret")
        try await eventually("loaded") { model.openItems.map(\.title) == ["Send invoice"] }
        #expect(model.connected == [.ticktick] && model.destination?.title == "Inbox")
        model.toggle(model.openItems[0])
        try await eventually("ticked") { transport.asked.contains { $0.path.hasSuffix("/complete") } }
        model.undoLast()
        try await eventually("taken back") { transport.asked.contains { $0.body["status"] as? Int == 0 && $0.path.hasPrefix("/open/v1/task/Send") } }
        model.stop()
    }
}

private struct NoReminders: RemindersProvider {
    let id = ConnectorID.reminders
    let access = RemindersAccess.notAsked
    func requestAccess() async {}
    func today(_ query: TaskQuery) async throws -> TaskList { TaskList(items: [], places: []) }
    func complete(_ item: TaskItem) async throws {}
    func undoComplete(_ item: TaskItem) async throws {}
    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) async throws {}
    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) async throws {}
}
