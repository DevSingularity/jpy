/// What people can change about Tasks. Every value needs a default.
struct TasksOptions: Codable, Equatable {
    enum Grouping: String, Codable, CaseIterable { case time, list }
    enum Order: String, Codable, CaseIterable { case due, priority }
    enum DefaultDue: String, Codable, CaseIterable { case today, tomorrow, none }
    enum Closed: String, Codable, CaseIterable { case left, next }

    /// `TaskPlace` identifiers. Hidden ones are kept, so a new list shows up by itself.
    var hiddenPlaces: Set<String> = []
    var grouping = Grouping.time
    var order = Order.due
    var overdueFirst = true
    var showsDone = false
    /// A `TaskPlace` identifier. nil uses the first service's own default list.
    var destination: String?
    /// For new tasks without a typed date.
    var defaultDue = DefaultDue.today
    var closed = Closed.left
}
