/// What people can change about component windows. Every value needs a default.
struct StandaloneOptions: Codable, Equatable {
    /// Empty until someone records one.
    var shortcuts: [ActivityID: HotKey] = [:]
}

/// Where a component opens.
enum ComponentPlace {
    case notch, window

    var other: ComponentPlace { self == .notch ? .window : .notch }
    var phrase: String { self == .notch ? "in the notch" : "in a window" }
}

extension PreferenceValues {
    /// Components kept in the notch open there. The rest get a window of their own.
    func place(of activity: ActivityID) -> ComponentPlace { isOnPage(activity) || pinned.contains(activity) ? .notch : .window }
}

extension ActivityID {
    /// Their job is about something outside the window, so a click elsewhere is part of using them:
    /// dragging a file in, picking the window to move, reading while a call is in front.
    var startsPinned: Bool { [.shelf, .windows, .prompter].contains(self) }
}
