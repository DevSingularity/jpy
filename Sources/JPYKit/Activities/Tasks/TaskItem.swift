import Foundation

enum TaskDue: Equatable, Sendable {
    /// Any time that day. Holds the start of the day.
    case day(Date)
    case time(Date)

    var date: Date {
        switch self {
        case .day(let date), .time(let date): date
        }
    }

    func isOverdue(at now: Date, calendar: Calendar) -> Bool {
        switch self {
        case .day(let day): day < calendar.startOfDay(for: now)
        case .time(let time): time < now
        }
    }

    func droppingTime(_ calendar: Calendar) -> TaskDue { .day(calendar.startOfDay(for: date)) }
}

enum TaskPriority: Int, Comparable, Sendable {
    case none, low, medium, high, urgent

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    var isRaised: Bool { self >= .high }
}

struct TaskItem: Identifiable, Equatable, Sendable {
    /// Where Linear moves an issue when it is done, and back again.
    struct Workflow: Equatable, Sendable {
        var open: String
        var done: String
    }

    var source: ConnectorID
    /// The service's own identifier.
    var key: String
    var title: String
    var due: TaskDue?
    /// Set when the time belongs to one time zone and does not follow the person.
    var zone: String?
    var priority = TaskPriority.none
    /// Completing one of these moves it to its next date, which the service cannot take back.
    var isRepeating = false
    /// A short code people know the task by, such as ENG-214.
    var code: String?
    /// Best first. The next one is tried when no app opens it.
    var links: [URL] = []
    var workflow: Workflow?
    /// The list, project or team it is in.
    var place: TaskPlace.ID?
    /// What somebody wrote below the title.
    var note: String?
    /// Not for today: due in the next seven days, or without a date.
    var isAhead = false
    /// False when the service cannot say where a finished task goes back to.
    var knowsStateBefore = true
    /// From its start until it is due. A move to a whole day loses it, and Undo brings it back.
    var length: TimeInterval = 0

    var id: String { "\(source.rawValue)/\(key)" }

    /// A repeating task has moved on to its next date.
    var canReopen: Bool { !isRepeating && knowsStateBefore }
    /// A repeating task follows its own rule, which a new date would break or shift.
    var canMove: Bool { due != nil && !isRepeating }

    /// Trimmed, and nil when nothing is left.
    static func note(_ text: String?) -> String? {
        let text = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : EventNotes.cut(text)
    }
}

/// A list, a project or a team.
struct TaskPlace: Identifiable, Equatable, Sendable {
    var source: ConnectorID
    /// The service's own identifier.
    var key: String
    var title: String
    var acceptsTasks = true
    /// Where the service itself puts new tasks.
    var isDefault = false
    /// Linear leaves new issues unassigned otherwise.
    var assignee: String?
    /// False where due dates have no time.
    var keepsTime = true

    var id: String { Self.id(source, key) }

    static func id(_ source: ConnectorID, _ key: String) -> String { "\(source.rawValue)/\(key)" }
}

struct TaskDraft: Equatable, Sendable {
    var title: String
    var due: TaskDue?
    /// The same for every try, so a service that takes one never adds the task twice.
    var id: UUID?
}

struct TaskQuery: Sendable {
    var now: Date
    var calendar: Calendar
    var includesDone = false
    var includesAhead = false

    var day: DateInterval { calendar.dateInterval(of: .day, for: now) ?? DateInterval(start: now, duration: 86400) }
    var lastDayAhead: Date { DayStrip.shift(now, by: 7, calendar: calendar) ?? day.end }

    func isAhead(_ due: TaskDue?) -> Bool {
        guard let date = due?.date else { return true }
        return date >= day.end && calendar.startOfDay(for: date) <= calendar.startOfDay(for: lastDayAhead)
    }
}

struct TaskList: Equatable, Sendable {
    var items: [TaskItem]
    var places: [TaskPlace]
    /// Finished today, newest first.
    var done: [TaskItem] = []
    /// The service has more open tasks than were read.
    var hasMore = false
    var includesAhead = false
    var hasMoreAhead = false

    /// Tasks without a date can pile up for years, and every row on screen costs work.
    static let aheadLimit = 50

    /// Adds what is ahead, the nearest first. What is in today's list already stays only there.
    mutating func look(ahead found: [TaskItem], _ query: TaskQuery, hasMore: Bool = false) {
        let known = Set(items.map(\.id))
        let ahead = found.filter { !known.contains($0.id) && query.isAhead($0.due) }.inReadingOrder(at: query.now, calendar: query.calendar)
        items += ahead.prefix(Self.aheadLimit).map { item in
            var item = item
            item.isAhead = true
            return item
        }
        (includesAhead, hasMoreAhead) = (true, hasMore || ahead.count > Self.aheadLimit)
    }
}

/// Rows under one heading. No title means no heading.
struct TaskGroup: Identifiable, Equatable {
    var id: String
    var title: String?
    var source: ConnectorID?
    var isDone = false
    var items: [TaskItem]
}

private struct Rank {
    var isLate: Bool
    var bucket: Int
    var date: Date
}

extension [TaskItem] {
    /// Whole-day tasks follow the timed ones of that day, and tasks without a date come last.
    func inReadingOrder(at now: Date, calendar: Calendar, order: TasksOptions.Order = .due, overdueFirst: Bool = true) -> [TaskItem] {
        func rank(_ item: TaskItem) -> Rank {
            guard let due = item.due else { return Rank(isLate: false, bucket: 3, date: .distantFuture) }
            if due.isOverdue(at: now, calendar: calendar) { return Rank(isLate: true, bucket: overdueFirst ? 0 : 2, date: due.date) }
            guard case .day(let day) = due else { return Rank(isLate: false, bucket: 1, date: due.date) }
            return Rank(isLate: false, bucket: 1, date: calendar.date(byAdding: .day, value: 1, to: day) ?? day)
        }
        return map { ($0, rank($0)) }.sorted { a, b in
            let ((x, i), (y, j)) = (a, b)
            if order == .priority {
                if overdueFirst, i.isLate != j.isLate { return i.isLate }
                if x.priority != y.priority { return x.priority > y.priority }
            }
            if (i.bucket, i.date) != (j.bucket, j.date) { return (i.bucket, i.date) < (j.bucket, j.date) }
            if x.priority != y.priority { return x.priority > y.priority }
            return (x.title, x.id) < (y.title, y.id)
        }.map(\.0)
    }

    /// One group per place, in the order the services list them.
    func grouped(by places: [TaskPlace]) -> [TaskGroup] {
        let byPlace = Dictionary(grouping: self) { item in places.contains { $0.id == item.place } ? item.place : nil }
        let known = places.compactMap { place in
            byPlace[place.id].map { TaskGroup(id: place.id, title: place.title, source: place.source, items: $0) }
        }
        return known + (byPlace[nil].map { [TaskGroup(id: "other", title: "Other", items: $0)] } ?? [])
    }
}

extension TaskDue {
    /// The same time on another day, or any time that day once the time is over.
    func moved(to day: Date, now: Date, calendar: Calendar) -> TaskDue {
        // "Today" can be picked a moment before midnight.
        let day = calendar.startOfDay(for: max(day, calendar.startOfDay(for: now)))
        guard case .time(let time) = self else { return .day(day) }
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        guard let date = calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day), date > now else { return .day(day) }
        return .time(date)
    }

    /// "14:00" today, "Tomorrow, 14:00", "Fri, 14:00" this week, "9 Mar" beyond that or in the past.
    func label(at now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        style = switch days {
        case 2...6: style.weekday(.abbreviated)
        default: style.month(.abbreviated).day()
        }
        let day = switch days {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: date.formatted(style)
        }
        guard case .time = self, days >= 0 else { return day }
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        return days == 0 ? time : "\(day), \(time)"
    }
}
