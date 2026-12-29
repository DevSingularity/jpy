import Foundation

/// A typed task the service has not confirmed yet.
struct UnsentTask: Codable, Equatable {
    /// Stays the same for every try, so the service can tell a repeat from a second task.
    var id = UUID()
    var text: String
    var place: TaskPlace.ID?
    var day: String?

    /// Edited, moved to another list or due on another day, it is a different task.
    func isSame(as other: UnsentTask) -> Bool { text == other.text && place == other.place && day == other.day }
}

/// What was typed and not sent, kept on disk so quitting does not lose it.
struct UnsentTasks: Codable, Equatable {
    var entry = ""
    /// The task that failed and was put back in the field.
    var inField: UnsentTask?
    var waiting: [UnsentTask] = []
}
