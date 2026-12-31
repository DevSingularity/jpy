import Foundation

enum TasksDemo {
    static func lists(on day: Date, calendar: Calendar) -> [ConnectorID: TaskList] {
        func on(_ days: Int) -> TaskDue { .day(DayStrip.shift(day, by: days, calendar: calendar) ?? day) }
        func at(_ hour: Int, _ minute: Int = 0) -> TaskDue {
            .time(calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day)
        }
        func task(_ place: TaskPlace, _ title: String, _ due: TaskDue?, _ priority: TaskPriority = .none, code: String? = nil, note: String? = nil) -> TaskItem {
            TaskItem(source: place.source, key: title, title: title, due: due, priority: priority, code: code,
                     workflow: place.source == .linear ? .init(open: "open", done: "done") : nil, place: place.id, note: note)
        }
        let home = TaskPlace(source: .reminders, key: "home", title: "Home", isDefault: true)
        let errands = TaskPlace(source: .reminders, key: "errands", title: "Errands")
        let inbox = TaskPlace(source: .todoist, key: "inbox", title: "Inbox", isDefault: true)
        let clients = TaskPlace(source: .todoist, key: "clients", title: "Clients")
        let engineering = TaskPlace(source: .linear, key: "eng", title: "Engineering", assignee: "me", keepsTime: false)
        func ahead(_ item: TaskItem) -> TaskItem {
            var item = item
            item.isAhead = true
            return item
        }
        return [
            .reminders: TaskList(items: [task(home, "Renew passport", on(-2), .high), task(errands, "Pick up parcel", at(17, 30)),
                                         task(home, "Water the plants", on(0)),
                                         ahead(task(home, "Call the landlord", on(1))), ahead(task(errands, "Buy a present for Mia", nil))],
                                 places: [home, errands], done: [task(home, "Pay the electricity bill", on(0))]),
            .todoist: TaskList(items: [task(clients, "Send invoice to Northwind", at(14), .high, note: "Purchase order 4471. Send it to accounts@example.com and copy Lena."), task(inbox, "Book train to Lyon", on(0)),
                                       ahead(task(clients, "Prepare the workshop", on(5), .high)), ahead(task(inbox, "Read about solar panels", nil))],
                               places: [inbox, clients], done: [task(clients, "Confirm the workshop date", on(0))]),
            .linear: TaskList(items: [task(engineering, "Fix sync after wake", on(-1), .urgent, code: "ENG-214"),
                                      task(engineering, "Write migration notes", on(0), .medium, code: "ENG-198"),
                                      ahead(task(engineering, "Review the search plan", on(2), code: "ENG-220"))],
                              places: [engineering]),
        ]
    }
}
