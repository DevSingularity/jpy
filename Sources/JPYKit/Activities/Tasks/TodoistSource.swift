import Foundation

extension ConnectorID {
    static let todoist = ConnectorID(
        rawValue: "todoist", title: "Todoist", symbol: "checkmark.circle", summary: "Tasks due today and overdue.",
        method: .token(page: URL(string: "https://app.todoist.com/app/settings/integrations/developer")!, hint: "Copy the API token from Todoist settings."),
        component: .tasks, tasks: { TodoistSource(token: $0, transport: $1) })
}

struct TodoistSource: TaskSource {
    let id = ConnectorID.todoist
    private let client: TaskClient
    private static let pageLimit = 5

    init(token: String, transport: any TaskTransport) {
        client = TaskClient(host: "api.todoist.com", authorization: "Bearer \(token)", transport: transport)
    }

    func today(_ query: TaskQuery) async throws -> TaskList {
        let mine = "!assigned to: others"
        async let open = tasks("(today | overdue) & \(mine)")
        async let projects: (found: [Project], hasMore: Bool) = pages("/api/v1/projects")
        var list = try await TaskList(items: open.found.map { $0.item(query.calendar) }, places: projects.found.map(\.place), hasMore: open.hasMore)
        if query.includesAhead {
            // Today is one of the eight. What is not ahead is left out again.
            let ahead = try await tasks("(8 days | no date) & \(mine)")
            list.look(ahead: ahead.found.map { $0.item(query.calendar) }, query, hasMore: ahead.hasMore)
        }
        if query.includesDone {
            let done: (found: [Entry], hasMore: Bool) = try await pages("/api/v1/tasks/completed/by_completion_date", [
                .init(name: "since", value: query.day.start.formatted(.iso8601)), .init(name: "until", value: query.day.end.formatted(.iso8601)),
                .init(name: "filter_query", value: mine), .init(name: "filter_lang", value: "en"),
            ])
            list.done = done.found.map { $0.item(query.calendar) }
        }
        return list
    }

    private func tasks(_ filter: String) async throws -> (found: [Entry], hasMore: Bool) {
        try await pages("/api/v1/tasks/filter", [.init(name: "query", value: filter), .init(name: "lang", value: "en")])
    }

    /// Stops after a few pages, and says when that was not the end.
    private func pages<Element: Decodable & Identifiable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> (found: [Element], hasMore: Bool) where Element.ID == String {
        var found: [Element] = []
        var seen: Set<String> = []
        var cursor: String?
        for _ in 0..<Self.pageLimit {
            let paging = [URLQueryItem(name: "limit", value: "200")] + (cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? [])
            let page = try JSONDecoder().decode(Page<Element>.self, from: await client.send(path, query: query + paging))
            // An entry can show up twice when the list changes between pages.
            found += (page.results ?? page.items ?? []).filter { seen.insert($0.id).inserted }
            cursor = page.next_cursor
            if cursor == nil { break }
        }
        return (found, cursor != nil)
    }

    func complete(_ item: TaskItem) async throws { try await post("/api/v1/tasks/\(item.key)/close") }
    func undoComplete(_ item: TaskItem) async throws { try await post("/api/v1/tasks/\(item.key)/reopen") }

    /// Through Sync, because only its commands have an id. Todoist runs one id once, however often it is sent.
    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) async throws {
        try await run(Command(type: "item_add", uuid: (draft.id ?? UUID()).uuidString.lowercased(), temp_id: UUID().uuidString.lowercased(),
                              args: .init(content: draft.title, project_id: place.key, due: draft.due.map { .init($0, calendar) })))
    }

    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) async throws {
        // The list can be minutes old, and a plain date would end a rule somebody set in the meantime.
        let now = try JSONDecoder().decode(Current.self, from: await client.send("/api/v1/tasks/\(item.key)"))
        guard now.due?.is_recurring != true else { throw TaskFailure.repeats }
        do {
            try await run(Command(type: "item_update", uuid: UUID().uuidString.lowercased(), args: .init(id: item.key, due: .init(due, calendar, zone: item.zone))))
        } catch TaskFailure.noList { throw TaskFailure.notFound }
    }

    private func run(_ command: Command) async throws {
        let commands = String(decoding: try JSONEncoder().encode([command]), as: UTF8.self)
        let form = "commands=" + (commands.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        let answer = try await client.send("/api/v1/sync", body: Data(form.utf8), method: "POST", type: "application/x-www-form-urlencoded")
        guard let result = try JSONDecoder().decode(SyncAnswer.self, from: answer).sync_status[command.uuid] else { throw TaskFailure.unreadable }
        if let failure = result.failure { throw failure }
    }

    private struct Current: Decodable {
        struct Due: Decodable { var is_recurring: Bool? }
        var due: Due?
    }

    private struct Command: Encodable {
        struct Due: Encodable {
            var date: String
            var timezone: String?

            /// Without a time zone the time is floating, the kind Todoist itself creates. With one, it is sent in UTC.
            init(_ due: TaskDue, _ calendar: Calendar, zone: String? = nil) {
                if let zone, case .time(let time) = due {
                    (date, timezone) = (time.formatted(.iso8601), zone)
                    return
                }
                let day = Stamp.day(due.date, calendar)
                date = if case .time(let time) = due { "\(day)T\(Stamp.minute(time, calendar)):00" } else { day }
            }
        }
        struct Arguments: Encodable {
            var id, content, project_id: String?
            var due: Due?
        }
        var type, uuid: String
        var temp_id: String?
        var args: Arguments
    }

    /// "ok", or an object that says what went wrong.
    private struct SyncAnswer: Decodable {
        struct Result: Decodable {
            private struct Problem: Decodable { var http_code: Int? }
            var failure: TaskFailure?

            init(from decoder: Decoder) throws {
                let value = try decoder.singleValueContainer()
                if (try? value.decode(String.self)) == "ok" { return }
                failure = switch try value.decode(Problem.self).http_code {
                case 401: .refused
                case 403: .forbidden
                case 404: .noList
                case 429: .rateLimited(until: RetryAfter.date(nil, now: Date()))
                case let code?: .server(status: code)
                case nil: .unreadable
                }
            }
        }
        var sync_status: [String: Result]
    }

    private func post(_ path: String) async throws {
        _ = try await client.send(path, method: "POST")
    }

    /// Finished tasks come as `items`, everything else as `results`.
    private struct Page<Element: Decodable>: Decodable {
        var results: [Element]?
        var items: [Element]?
        var next_cursor: String?
    }

    private struct Project: Decodable, Identifiable {
        var id, name: String
        var inbox_project: Bool?
        var is_frozen: Bool?

        var place: TaskPlace {
            TaskPlace(source: .todoist, key: id, title: name, acceptsTasks: is_frozen != true, isDefault: inbox_project == true)
        }
    }

    private struct Entry: Decodable, Identifiable {
        struct Due: Decodable {
            var date: String
            var timezone: String?
            var is_recurring: Bool?
        }
        var id: String
        var content: String
        var description: String?
        var project_id: String?
        var priority: Int?
        var due: Due?

        func item(_ calendar: Calendar) -> TaskItem {
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            let plain = (try? AttributedString(markdown: content, options: options)).map { String($0.characters) }
            return TaskItem(source: .todoist, key: id, title: plain ?? content, due: due.flatMap { Stamp.due($0.date, calendar) }, zone: due?.timezone,
                            priority: TaskPriority(rawValue: (priority ?? 1) == 1 ? 0 : priority ?? 0) ?? .none,
                            isRepeating: due?.is_recurring ?? false,
                            links: ["todoist://task?id=\(id)", "https://app.todoist.com/app/task/\(id)"].compactMap(URL.init),
                            place: project_id.map { TaskPlace.id(.todoist, $0) }, note: TaskItem.note(description))
        }
    }
}

/// Dates as the services write them.
enum Stamp {
    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = Calendar.gregorian(in: calendar.timeZone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func minute(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// "2026-03-11", "2026-03-11T14:00:00" in the user's own time, or the same with a Z in UTC.
    static func due(_ text: String, _ calendar: Calendar) -> TaskDue? {
        let isUTC = text.hasSuffix("Z")
        let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard numbers.count >= 3 else { return nil }
        let hasTime = numbers.count >= 5
        let parts = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: hasTime ? numbers[3] : 0,
                                   minute: hasTime ? numbers[4] : 0)
        guard let date = Calendar.gregorian(in: isUTC ? .gmt : calendar.timeZone).date(from: parts) else { return nil }
        return hasTime ? .time(date) : .day(calendar.startOfDay(for: date))
    }
}
