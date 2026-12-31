import EventKit

extension ConnectorID {
    static let reminders = ConnectorID(rawValue: "reminders", title: "Reminders", symbol: "checklist", summary: "Your Apple Reminders lists.", method: .system, component: .tasks)
}

enum RemindersAccess: Equatable, Sendable {
    case notAsked, denied, restricted, granted
}

/// Reminders with its permission, replaceable in tests.
protocol RemindersProvider: TaskSource {
    var access: RemindersAccess { get }
    func requestAccess() async
}

/// Keeps EventKit off the main thread and hands out plain values.
actor RemindersSource: RemindersProvider {
    nonisolated let id = ConnectorID.reminders
    private lazy var store = EKEventStore()
    private let status: @Sendable () -> EKAuthorizationStatus
    private var known: EKAuthorizationStatus?

    init(status: @escaping @Sendable () -> EKAuthorizationStatus = { EKEventStore.authorizationStatus(for: .reminder) }) { self.status = status }

    /// True once after the answer about access became another one, such as in System Settings after a refusal.
    func accessChanged() -> Bool {
        let now = status()
        defer { known = now }
        return known != nil && known != now
    }

    nonisolated var access: RemindersAccess {
        switch status() {
        case .notDetermined: .notAsked
        case .restricted: .restricted
        case .fullAccess: .granted
        default: .denied
        }
    }

    func requestAccess() async {
        // Declining is not an error, and the caller reads the resulting status either way.
        _ = try? await store.requestFullAccessToReminders()
        store.reset()
        known = status()
    }

    func today(_ query: TaskQuery) async throws -> TaskList {
        // A store made before access was given can stay empty until jpy starts again, so it starts over.
        if accessChanged() { store.reset() }
        let day = query.day
        // Without an end it also finds reminders without a date.
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: query.includesAhead ? nil : day.end, calendars: nil)
        let found = try await fetch(open, query.calendar)
        let normal = store.defaultCalendarForNewReminders()?.calendarIdentifier
        let places = store.calendars(for: .reminder).map {
            TaskPlace(source: id, key: $0.calendarIdentifier, title: $0.title, acceptsTasks: $0.allowsContentModifications, isDefault: $0.calendarIdentifier == normal)
        }
        var list = TaskList(items: found.filter { $0.due.map { $0.date < day.end } ?? false }, places: places)
        if query.includesAhead { list.look(ahead: found, query) }
        guard query.includesDone else { return list }
        let done = store.predicateForCompletedReminders(withCompletionDateStarting: day.start, ending: day.end, calendars: nil)
        list.done = try await fetch(done, query.calendar)
        return list
    }

    private func fetch(_ predicate: NSPredicate, _ calendar: Calendar) async throws -> [TaskItem] {
        let items: [TaskItem]? = await withCheckedContinuation { finished in
            store.fetchReminders(matching: predicate) { reminders in
                finished.resume(returning: reminders?.sorted { ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast) }
                    .map { Self.item($0, calendar: calendar) })
            }
        }
        guard let items else { throw TaskFailure.unreadable }
        return items
    }

    func complete(_ item: TaskItem) throws { try set(item, isCompleted: true) }
    func undoComplete(_ item: TaskItem) throws { try set(item, isCompleted: false) }

    private func set(_ item: TaskItem, isCompleted: Bool) throws {
        guard let reminder = store.calendarItem(withIdentifier: item.key) as? EKReminder else { throw TaskFailure.notFound }
        reminder.isCompleted = isCompleted
        try store.save(reminder, commit: true)
    }

    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) throws {
        guard let reminder = store.calendarItem(withIdentifier: item.key) as? EKReminder else { throw TaskFailure.notFound }
        let before = reminder.dueDateComponents.flatMap { Self.due($0, calendar: calendar) }
        reminder.dueDateComponents = Self.components(due, timeZone: calendar.timeZone)
        // Its alerts are on dates of their own and would still go off on the old day.
        for alarm in reminder.alarms ?? [] {
            if let before, let date = alarm.absoluteDate { alarm.absoluteDate = Self.moved(date, from: before, to: due, calendar: calendar) }
        }
        do { try store.save(reminder, commit: true) } catch {
            reminder.reset()
            throw error
        }
    }

    /// Later or earlier by as many days as the task, at the same time.
    static func moved(_ alarm: Date, from old: TaskDue, to new: TaskDue, calendar: Calendar) -> Date {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: old.date), to: calendar.startOfDay(for: new.date)).day ?? 0
        return calendar.date(byAdding: .day, value: days, to: alarm) ?? alarm
    }

    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) throws {
        guard let list = store.calendar(withIdentifier: place.key) else { throw TaskFailure.noList }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = draft.title
        if let due = draft.due {
            reminder.dueDateComponents = Self.components(due, timeZone: calendar.timeZone)
            // Reminders only notifies when there is an alarm.
            if case .time(let time) = due { reminder.addAlarm(EKAlarm(absoluteDate: time)) }
        }
        try store.save(reminder, commit: true)
    }

    private static func item(_ reminder: EKReminder, calendar: Calendar) -> TaskItem {
        let title = reminder.title ?? ""
        let link = reminder.calendarItemExternalIdentifier.flatMap { URL(string: "x-apple-reminderkit://REMCDReminder/\($0)") }
        return TaskItem(source: .reminders, key: reminder.calendarItemIdentifier, title: title.isEmpty ? "Untitled reminder" : title,
                        due: reminder.dueDateComponents.flatMap { due($0, calendar: calendar) }, priority: priority(reminder.priority), isRepeating: reminder.hasRecurrenceRules,
                        links: [link].compactMap { $0 }, place: reminder.calendar.map { TaskPlace.id(.reminders, $0.calendarIdentifier) },
                        note: TaskItem.note(reminder.notes))
    }

    static func due(_ parts: DateComponents, calendar: Calendar) -> TaskDue? {
        let gregorian = Calendar.gregorian(in: (parts.hour == nil ? nil : parts.timeZone) ?? calendar.timeZone)
        guard let date = gregorian.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: parts.hour, minute: parts.minute))
        else { return nil }
        return parts.hour == nil ? .day(calendar.startOfDay(for: date)) : .time(date)
    }

    /// EventKit raises an exception unless the calendar is Gregorian.
    static func components(_ due: TaskDue, timeZone: TimeZone) -> DateComponents {
        let gregorian = Calendar.gregorian(in: timeZone)
        let units: Set<Calendar.Component> = if case .time = due { [.year, .month, .day, .hour, .minute] } else { [.year, .month, .day] }
        var parts = gregorian.dateComponents(units, from: due.date)
        parts.calendar = gregorian
        return parts
    }

    /// 1 is the highest, 9 the lowest and 0 means none.
    static func priority(_ value: Int) -> TaskPriority {
        switch value {
        case 1...4: .high
        case 5: .medium
        case 6...9: .low
        default: .none
        }
    }
}
