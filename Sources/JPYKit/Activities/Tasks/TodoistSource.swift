import Foundation

struct TodoistSource: TaskSource {
    let id = ConnectorID.todoist
    private let client: TaskClient
    private static let pageLimit = 5

    init(token: String, transport: any TaskTransport) {
        client = TaskClient(host: "api.todoist.com", authorization: "Bearer \(token)", transport: transport)
    }

    func today(now: Date, calendar: Calendar) async throws -> TaskList {
        var items: [TaskItem] = []
        var seen: Set<String> = []
        var cursor: String?
        for _ in 0..<Self.pageLimit {
            var query = [URLQueryItem(name: "query", value: "(today | overdue) & !assigned to: others"),
                         URLQueryItem(name: "lang", value: "en"), URLQueryItem(name: "limit", value: "200")]
            if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
            let page = try JSONDecoder().decode(Page.self, from: await client.send("/api/v1/tasks/filter", query: query))
            // A task can show up twice when the list changes between pages.
            items += page.results.filter { seen.insert($0.id).inserted }.map { $0.item(calendar) }
            cursor = page.next_cursor
            if cursor == nil { break }
        }
        return TaskList(items: items, destinations: [TaskDestination(source: id)])
    }

    func complete(_ item: TaskItem) async throws { try await post("/api/v1/tasks/\(item.key)/close") }
    func undoComplete(_ item: TaskItem) async throws { try await post("/api/v1/tasks/\(item.key)/reopen") }

    func add(_ draft: TaskDraft, to destination: TaskDestination, calendar: Calendar) async throws {
        var body = ["content": draft.title]
        switch draft.due {
        case .day(let day): body["due_date"] = Stamp.day(day, calendar)
        case .time(let time):
            // A string gives a floating time, the kind Todoist itself creates.
            body["due_string"] = "\(Stamp.day(time, calendar)) \(Stamp.minute(time, calendar))"
            body["due_lang"] = "en"
        case nil: break
        }
        try await post("/api/v1/tasks", body: JSONEncoder().encode(body))
    }

    private func post(_ path: String, body: Data? = nil) async throws {
        _ = try await client.send(path, body: body, method: "POST")
    }

    private struct Page: Decodable {
        var results: [Entry]
        var next_cursor: String?
    }

    private struct Entry: Decodable {
        struct Due: Decodable {
            var date: String
            var is_recurring: Bool?
        }
        var id: String
        var content: String
        var priority: Int?
        var due: Due?

        func item(_ calendar: Calendar) -> TaskItem {
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            let plain = (try? AttributedString(markdown: content, options: options)).map { String($0.characters) }
            return TaskItem(source: .todoist, key: id, title: plain ?? content, due: due.flatMap { Stamp.due($0.date, calendar) },
                            priority: TaskPriority(rawValue: (priority ?? 1) == 1 ? 0 : priority ?? 0) ?? .none,
                            isRepeating: due?.is_recurring ?? false,
                            links: ["todoist://task?id=\(id)", "https://app.todoist.com/app/task/\(id)"].compactMap(URL.init))
        }
    }
}

/// Dates as the services write them.
enum Stamp {
    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = gregorian(calendar.timeZone).dateComponents([.year, .month, .day], from: date)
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
        guard let date = gregorian(isUTC ? .gmt : calendar.timeZone).date(from: parts) else { return nil }
        return hasTime ? .time(date) : .day(calendar.startOfDay(for: date))
    }

    private static func gregorian(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}
