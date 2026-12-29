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
    var priority = TaskPriority.none
    /// Completing one of these moves it to its next date, which the service cannot take back.
    var isRepeating = false
    /// A short code people know the task by, such as ENG-214.
    var code: String?
    /// Best first. The next one is tried when no app opens it.
    var links: [URL] = []
    var workflow: Workflow?

    var id: String { "\(source.rawValue)/\(key)" }
}

/// Where a new task can go.
struct TaskDestination: Identifiable, Equatable, Sendable {
    struct Team: Equatable, Sendable {
        var id: String
        var name: String
        var assignee: String
    }

    var source: ConnectorID
    var team: Team?

    var id: String { "\(source.rawValue)/\(team?.id ?? "")" }
    var title: String { team.map { "\(source.title), \($0.name)" } ?? source.title }
    /// Linear due dates have no time.
    var keepsTime: Bool { source != .linear }
}

struct TaskDraft: Equatable, Sendable {
    var title: String
    var due: TaskDue?
}

struct TaskList: Equatable, Sendable {
    var items: [TaskItem]
    var destinations: [TaskDestination]
}

extension [TaskItem] {
    /// Overdue first, then by due time, then by priority. Whole-day tasks follow the timed ones of that day.
    func inReadingOrder(at now: Date, calendar: Calendar) -> [TaskItem] {
        func rank(_ item: TaskItem) -> (Int, Date) {
            guard let due = item.due else { return (2, .distantFuture) }
            if due.isOverdue(at: now, calendar: calendar) { return (0, due.date) }
            guard case .day(let day) = due else { return (1, due.date) }
            return (1, calendar.date(byAdding: .day, value: 1, to: day) ?? day)
        }
        return sorted { a, b in
            let (x, y) = (rank(a), rank(b))
            if x != y { return x < y }
            if a.priority != b.priority { return a.priority > b.priority }
            return (a.title, a.id) < (b.title, b.id)
        }
    }
}

extension TaskDue {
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
