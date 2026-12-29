import Foundation

/// Events of today and tomorrow and open tasks, as they were when Search opened.
struct QuickAgenda {
    struct Event {
        let event: CalendarEvent
        let title: SearchText
        let joining: SearchText
    }

    var events: [Event] = []
    var tasks: [(item: TaskItem, title: SearchText)] = []

    init(events: [CalendarEvent] = [], tasks: [TaskItem] = []) {
        self.events = events.map { Event(event: $0, title: SearchText($0.title), joining: SearchText("Join \($0.title)")) }
        self.tasks = tasks.map { ($0, SearchText($0.title)) }
    }
}

/// An event as one row: joined while its call is near, shown in Calendar otherwise.
struct QuickEvent: Equatable {
    var event: CalendarEvent
    var joins: Bool
    var when: String

    init(_ event: CalendarEvent, at now: Date, calendar: Calendar = .current) {
        self.event = event
        joins = NextEvent.canJoin(event, at: now)
        let day = calendar.isDate(event.start, inSameDayAs: now) || event.start < now ? "Today" : "Tomorrow"
        when = event.isAllDay ? day : "\(day), \(event.start.formatted(date: .omitted, time: .shortened))"
    }

    var title: String { joins ? "Join \(event.title)" : event.title }
}

/// Where Search gets events and tasks, and what it does with them. Loading never asks for access and never goes online.
@MainActor
struct QuickAgendaSource {
    var load: () async -> QuickAgenda
    var join: (CalendarEvent) -> Void
    var show: (CalendarEvent) -> Void
    var open: (TaskItem) -> Void
}

extension QuickAgenda {
    static func demoEvents(at now: Date) -> [CalendarEvent] {
        let call = URL(string: "https://meet.google.com/abc-defg-hij").flatMap { MeetingLink($0) }
        return [CalendarEvent(item: "review", title: "Design review", start: now + 300, end: now + 2700, calendarID: "work", color: Theme.blue, meeting: call),
                CalendarEvent(item: "crit", title: "Design critique", start: now + 86_400, end: now + 90_000, calendarID: "work", color: Theme.blue, meeting: call)]
    }

    static let demoTasks = [TaskItem(source: .todoist, key: "1", title: "Send the design to print")]
}
