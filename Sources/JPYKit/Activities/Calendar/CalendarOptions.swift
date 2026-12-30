import Foundation

/// What people can change about Calendar. Every value needs a default.
struct CalendarOptions: Codable, Equatable {
    enum ClosedText: String, Codable, CaseIterable {
        case both, place, time, title

        var name: String {
            switch self {
            case .time: "Time until it starts"
            case .title: "Its title"
            case .both: "Title and time"
            case .place: "Place and time"
            }
        }
    }

    enum Strip: String, Codable, CaseIterable {
        case centred, monday, sunday, saturday

        var name: String {
            switch self {
            case .centred: "Chosen day in the middle"
            case .monday: "Week from Monday"
            case .sunday: "Week from Sunday"
            case .saturday: "Week from Saturday"
            }
        }

        /// As Calendar counts them, Sunday is 1.
        var firstWeekday: Int? {
            switch self {
            case .centred: nil
            case .monday: 2
            case .sunday: 1
            case .saturday: 7
            }
        }
    }

    static let notices = [5, 10, 15, 30, 60]
    static let reaches = [0, 1, 2, 6]

    var closedText = ClosedText.both
    /// Minutes before an event that it shows up.
    var notice = 15
    var announcesCalls = true
    /// Beside the camera, a few minutes before a call.
    var offersMirror = true
    var keepsWorkingHours = false
    var workStart = 9
    var workEnd = 18
    var strip = Strip.centred
    /// Days listed after the chosen one.
    var daysAhead = 0
    var showsAllDay = true
    var showsDeclined = false
    /// The browser calls open in, by bundle identifier. nil is the usual one.
    var callBrowser: String?
}

extension CalendarOptions {
    func shows(_ event: CalendarEvent) -> Bool {
        (showsAllDay || !event.isAllDay) && (showsDeclined || !event.isDeclined)
    }

    /// Working hours only quiet the closed notch. The tile always shows the whole day.
    func announces(_ event: CalendarEvent, calendar: Calendar) -> Bool {
        guard keepsWorkingHours else { return true }
        let hour = calendar.component(.hour, from: event.start)
        return !calendar.isDateInWeekend(event.start) && hour >= workStart && hour < workEnd
    }
}
