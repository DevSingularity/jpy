import Foundation

extension ConnectorID {
    static let ticktick = ConnectorID(
        rawValue: "ticktick", title: "TickTick", symbol: "checkmark.diamond", summary: "Tasks due today and overdue.",
        method: .token(page: URL(string: "https://ticktick.com/webapp/")!, hint: "On the web, click your picture, then Settings, Account, API Token."),
        component: .tasks, tasks: { TickTickSource(token: $0, transport: $1) })
}

struct TickTickSource: TaskSource {
    let id = ConnectorID.ticktick
    private let client: TaskClient
    /// TickTick answers with this many at most, and does not say when there are more.
    static let answerLimit = 200

    init(token: String, transport: any TaskTransport) {
        client = TaskClient(host: "api.ticktick.com", authorization: "Bearer \(token)", transport: transport)
    }

    func today(_ query: TaskQuery) async throws -> TaskList {
        let end = query.day.end.addingTimeInterval(Self.farthestClock)
        async let open = tasks(until: end)
        async let projects = read([Project].self, "/open/v1/project")
        let found = try await open
        // What goes by the clock of another time zone can have begun there and still be tomorrow here.
        let begun = found.filter { ($0.begins(query.calendar) ?? .distantPast) < query.day.end }
        var list = try await TaskList(items: begun.map { $0.item(query.calendar) }, places: [Self.inbox] + projects.compactMap(\.place), hasMore: found.count >= Self.answerLimit)
        if query.includesAhead {
            // There is no way to ask for tasks without a date, so they are picked out of all of them.
            let last = query.calendar.dateInterval(of: .day, for: query.lastDayAhead)?.end ?? query.lastDayAhead
            async let dated = tasks(from: end, until: last.addingTimeInterval(Self.farthestClock))
            async let all = tasks()
            let (week, whole) = try await (dated, all)
            list.look(ahead: (found + week + whole.filter { $0.end == nil }).map { $0.item(query.calendar) }, query, hasMore: max(week.count, whole.count) >= Self.answerLimit)
        }
        if query.includesDone {
            let day = Wanted(startDate: Moment.text(query.day.start), endDate: Self.lastMoment(before: query.day.end))
            let done = try await read([Entry].self, "/open/v1/task/completed", day).filter { $0.status == 2 }
            list.done = done.map { (Moment.date($0.completedTime) ?? .distantPast, $0) }.sorted { $0.0 > $1.0 }.map { $0.1.item(query.calendar) }
        }
        return list
    }

    /// No clock on Earth is further behind another one. A task that travels along is found by the moment its old clock shows the time, which after flying east is later than here.
    private static let farthestClock: TimeInterval = 26 * 3600

    /// TickTick goes by the day a task starts. For all but those over several days, that is the day it is due.
    private func tasks(from start: Date? = nil, until end: Date? = nil) async throws -> [Entry] {
        try await read([Entry].self, "/open/v1/task/filter",
                       Wanted(startDate: start.map(Moment.text), endDate: end.map(Self.lastMoment), status: [0], kind: ["TEXT", "CHECKLIST"]))
    }

    /// Both ends of a range count.
    private static func lastMoment(before end: Date) -> String { Moment.text(end.addingTimeInterval(-1)) }

    func complete(_ item: TaskItem) async throws { _ = try await client.send(Address(item).path + "/complete", method: "POST") }

    func undoComplete(_ item: TaskItem) async throws {
        var change = Change(at: Address(item))
        change.status = 0
        try await send(change)
    }

    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) async throws {
        // The list can be minutes old, and a new date would end a rule somebody set in the meantime.
        let now = try await read(Entry.self, Address(item).path)
        guard !now.isRepeating else { throw TaskFailure.repeats }
        var change = Change(at: Address(item))
        change.set(due, calendar, before: now, length: now.isAllDay == true ? item.length : now.length)
        try await send(change)
    }

    /// TickTick knows no name for a try, so a second one after a lost answer can add the task twice.
    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) async throws {
        var task = Change(projectId: place.key, title: draft.title)
        if let due = draft.due { task.set(due, calendar) }
        // As in Reminders: without it nobody is told when it is time.
        if case .time = draft.due { task.reminders = ["TRIGGER:PT0S"] }
        do { try await send(task) } catch TaskFailure.notFound { throw TaskFailure.noList } catch TaskFailure.server(status: 409) { throw TaskFailure.fullList }
    }

    private func send(_ change: Change) async throws {
        _ = try await client.send("/open/v1/task" + (change.id.map { "/\($0)" } ?? ""), body: JSONEncoder().encode(change), method: "POST")
    }

    private func read<Answer: Decodable>(_ type: Answer.Type, _ path: String, _ wanted: Wanted? = nil) async throws -> Answer {
        try JSONDecoder().decode(type, from: await client.send(path, body: wanted.map { try JSONEncoder().encode($0) }, method: wanted == nil ? "GET" : "POST"))
    }

    /// It is not among the projects. Tasks in it name it with a number behind, and TickTick takes the short name.
    fileprivate static let inbox = TaskPlace(source: .ticktick, key: "inbox", title: "Inbox", isDefault: true)
    fileprivate static func list(_ project: String) -> String { project.hasPrefix(inbox.key) ? inbox.key : project }
}

/// TickTick finds a task only together with its project, so the key of an item holds both.
private struct Address {
    var project, task: String

    init(_ item: TaskItem) {
        let parts = item.key.split(separator: "/", maxSplits: 1).map(String.init)
        (project, task) = parts.count == 2 ? (parts[0], parts[1]) : (TickTickSource.inbox.key, item.key)
    }

    var path: String { "/open/v1/project/\(project)/task/\(task)" }
}

/// "2026-03-11T14:00:00+0000", with or without thousandths of a second.
private enum Moment {
    private static let formats = ["yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss.SSSZ"].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = format
        return formatter
    }

    static func text(_ date: Date) -> String { formats[0].string(from: date) }
    static func date(_ text: String?) -> Date? { text.flatMap { text in formats.lazy.compactMap { $0.date(from: text) }.first } }
}

// MARK: Wire format

private struct Wanted: Encodable {
    var startDate, endDate: String?
    var status: [Int]?
    var kind: [String]?
}

private struct Project: Decodable {
    var id, name: String
    var closed: Bool?
    var permission, kind: String?

    /// nil for a list of notes.
    var place: TaskPlace? {
        guard kind != "NOTE", TickTickSource.list(id) == id, id != TickTickSource.inbox.key else { return nil }
        return TaskPlace(source: .ticktick, key: id, title: UntrustedText.line(name, limit: 200) ?? "Untitled list", acceptsTasks: closed != true && (permission ?? "write") == "write")
    }
}

/// Only what is in it changes.
private struct Change: Encodable {
    var id: String?
    var projectId: String
    var title, startDate, dueDate, timeZone: String?
    var isAllDay: Bool?
    var status: Int?
    var reminders: [String]?

    init(projectId: String, title: String) { (self.projectId, self.title) = (projectId, title) }
    init(at address: Address) { (id, projectId) = (address.task, address.project) }

    /// A task over several days keeps its length.
    mutating func set(_ due: TaskDue, _ calendar: Calendar, before: Entry? = nil, length: TimeInterval = 0) {
        let zone = before?.zone ?? calendar.timeZone, there = Calendar.gregorian(in: zone)
        if before?.zone == nil { timeZone = zone.identifier }
        let start: Date, end: Date
        switch due {
        case .time(let time):
            end = before?.isFloating == true ? time.sameClock(in: zone, from: calendar.timeZone) : time
            start = end.addingTimeInterval(-length)
        case .day(let day):
            let last = there.startOfDay(for: day.sameClock(in: zone, from: calendar.timeZone))
            let days = before.flatMap { task in task.start.flatMap { start in task.end.flatMap { there.dateComponents([.day], from: there.startOfDay(for: start), to: there.startOfDay(for: $0)).day } } } ?? 0
            start = there.date(byAdding: .day, value: -max(0, days), to: last) ?? last
            end = days > 0 ? there.date(byAdding: .day, value: 1, to: last) ?? last : last
        }
        if case .time = due { isAllDay = false } else { isAllDay = true }
        (startDate, dueDate) = (Moment.text(start), Moment.text(end))
    }
}

private struct Entry: Decodable {
    var id: String
    var projectId, title, content, desc, timeZone, repeatFlag: String?
    var isAllDay, isFloating: Bool?
    var startDate, dueDate, completedTime: String?
    /// Not whole numbers, so an absurd one does not cost the whole list.
    var priority, status: Double?

    var zone: TimeZone? { timeZone.flatMap(TimeZone.init(identifier:)) }
    var isRepeating: Bool { repeatFlag?.isEmpty == false }
    var start: Date? { Moment.date(startDate) }
    /// When it is due. Whole days end with the start of the next day, unless it is a single one.
    var end: Date? {
        guard let due = Moment.date(dueDate) else { return start }
        guard isAllDay == true, let start, due > start else { return due }
        return Calendar.gregorian(in: zone ?? .gmt).date(byAdding: .day, value: -1, to: due)
    }
    var length: TimeInterval { start.flatMap { start in end.map { max(0, $0.timeIntervalSince(start)) } } ?? 0 }

    func item(_ calendar: Calendar) -> TaskItem {
        let project = projectId ?? TickTickSource.inbox.key, list = TickTickSource.list(project)
        let priority: TaskPriority = switch self.priority {
        case 1: .low
        case 3: .medium
        case 5: .high
        default: .none
        }
        return TaskItem(source: .ticktick, key: "\(project)/\(id)", title: title.flatMap { UntrustedText.line($0, limit: 500) } ?? "Untitled task", due: due(calendar),
                        priority: priority, isRepeating: isRepeating,
                        links: ["ticktick://widget.view.task.in.project/\(project)/\(id)", "https://ticktick.com/webapp/#p/\(list)/tasks/\(id)"].compactMap(URL.init),
                        place: TaskPlace.id(.ticktick, list), note: TaskItem.note(content) ?? TaskItem.note(desc), length: isAllDay == true ? 0 : length)
    }

    func begins(_ calendar: Calendar) -> Date? { start.map { here($0, calendar) } }

    private func due(_ calendar: Calendar) -> TaskDue? {
        guard let date = end.map({ here($0, calendar) }) else { return nil }
        return isAllDay == true ? .day(calendar.startOfDay(for: date)) : .time(date)
    }

    /// A whole day, and a time that travels along, are what a clock in the zone of the task shows, wherever the person is.
    private func here(_ date: Date, _ calendar: Calendar) -> Date {
        isAllDay == true || isFloating == true ? date.sameClock(in: calendar.timeZone, from: zone ?? calendar.timeZone) : date
    }
}

private extension Date {
    /// The moment a clock in `zone` shows what one in `other` shows now.
    func sameClock(in zone: TimeZone, from other: TimeZone) -> Date {
        let parts = Calendar.gregorian(in: other).dateComponents([.year, .month, .day, .hour, .minute], from: self)
        return Calendar.gregorian(in: zone).date(from: parts) ?? self
    }
}
