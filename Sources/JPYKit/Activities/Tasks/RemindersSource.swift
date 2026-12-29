import EventKit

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

    nonisolated var access: RemindersAccess {
        switch EKEventStore.authorizationStatus(for: .reminder) {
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
    }

    func today(now: Date, calendar: Calendar) async throws -> TaskList {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
        let items: [TaskItem]? = await withCheckedContinuation { done in
            store.fetchReminders(matching: predicate) { reminders in
                done.resume(returning: reminders?.compactMap { Self.item($0, before: end, calendar: calendar) })
            }
        }
        guard let items else { throw TaskFailure.unreadable }
        return TaskList(items: items, destinations: [TaskDestination(source: id)])
    }

    func complete(_ item: TaskItem) throws { try set(item, isCompleted: true) }
    func undoComplete(_ item: TaskItem) throws { try set(item, isCompleted: false) }

    private func set(_ item: TaskItem, isCompleted: Bool) throws {
        guard let reminder = store.calendarItem(withIdentifier: item.key) as? EKReminder else { throw TaskFailure.notFound }
        reminder.isCompleted = isCompleted
        try store.save(reminder, commit: true)
    }

    func add(_ draft: TaskDraft, to destination: TaskDestination, calendar: Calendar) throws {
        guard let list = store.defaultCalendarForNewReminders() else { throw TaskFailure.noList }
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

    private static func item(_ reminder: EKReminder, before end: Date, calendar: Calendar) -> TaskItem? {
        guard let parts = reminder.dueDateComponents, let due = due(parts, calendar: calendar), due.date < end else { return nil }
        let title = reminder.title ?? ""
        let link = reminder.calendarItemExternalIdentifier.flatMap { URL(string: "x-apple-reminderkit://REMCDReminder/\($0)") }
        return TaskItem(source: .reminders, key: reminder.calendarItemIdentifier, title: title.isEmpty ? "Untitled reminder" : title,
                        due: due, priority: priority(reminder.priority), isRepeating: reminder.hasRecurrenceRules,
                        links: [link].compactMap { $0 })
    }

    static func due(_ parts: DateComponents, calendar: Calendar) -> TaskDue? {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = (parts.hour == nil ? nil : parts.timeZone) ?? calendar.timeZone
        guard let date = gregorian.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: parts.hour, minute: parts.minute))
        else { return nil }
        return parts.hour == nil ? .day(calendar.startOfDay(for: date)) : .time(date)
    }

    /// EventKit raises an exception unless the calendar is Gregorian.
    static func components(_ due: TaskDue, timeZone: TimeZone) -> DateComponents {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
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
