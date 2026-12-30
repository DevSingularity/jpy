import Foundation

/// What the card says. Without details it names nothing, because others may be looking.
struct MeetingAlertCard: Equatable {
    /// More would not be read in time.
    static let limit = 4

    struct Line: Equatable, Identifiable {
        var event: CalendarEvent
        var title: String
        var when: String
        var time: String
        var place: String?
        var people: String?

        var id: CalendarEvent.ID { event.id }
    }

    let title: String
    let when: String
    /// Empty without details.
    let lines: [Line]
    let more: Int
    /// For the large button. Of several events, each line has its own, unless nothing is named.
    let call: CalendarEvent?

    init?(events: [CalendarEvent], now: Date, showsDetails: Bool, calendar: Calendar = .current, locale: Locale = .current) {
        guard let first = events.first else { return nil }
        let isOne = events.count == 1, shown = showsDetails ? events : [], calls = events.filter { $0.meeting != nil }
        title = isOne ? shown.first.map { Self.clean($0.title, limit: 160) } ?? "An event" : "\(events.count) events"
        let start = Self.when(first.start, at: now)
        when = isOne ? start : events.allSatisfy { $0.start == first.start } ? start.replacing("Starts", with: "Start") : "The first \(start.prefix(1).lowercased())\(start.dropFirst())"
        lines = shown.prefix(Self.limit).map { event in
            Line(event: event, title: Self.clean(event.title, limit: 160), when: Self.when(event.start, at: now),
                 time: DaySchedule(day: event.start, events: [event], calendar: calendar).timeText(for: event, locale: locale, timeZone: calendar.timeZone),
                 place: event.shownPlace.map { Self.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 }, people: Self.people(event.guests))
        }
        more = max(shown.count - Self.limit, 0)
        call = calls.count == 1 && (isOne || !showsDetails) ? calls.first : nil
    }

    var spoken: String {
        let rest = lines.count == 1 ? [lines[0].place].compactMap { $0 } : lines.map(\.title)
        return ([title, when] + rest).joined(separator: ", ")
    }

    static func when(_ start: Date, at now: Date) -> String {
        let wait = start.timeIntervalSince(now)
        if wait > 0 { return "Starts \(NextEvent.spokenWait(wait))" }
        let minutes = (-wait / 60).rounded(.down)
        return minutes < 1 ? "Starts now" : "Started \(NextEvent.spoken(minutes * 60)) ago"
    }

    /// "With Ana, Sam and 3 more", without the person and whoever said no.
    static func people(_ guests: [EventGuest], limit: Int = 3) -> String? {
        let names = guests.filter { $0.answer != .no && $0.name != "You" }.map { clean($0.name, limit: 40) }.filter { !$0.isEmpty }
        guard let last = names.last else { return nil }
        if names.count > limit { return "With \(names.prefix(limit).joined(separator: ", ")) and \(names.count - limit) more" }
        return names.count == 1 ? "With \(last)" : "With \(names.dropLast().joined(separator: ", ")) and \(last)"
    }

    /// Whoever sends an invitation writes these. One line, nothing that hides or turns text around, and not all of a very long one.
    static func clean(_ text: String, limit: Int) -> String {
        var line = String.UnicodeScalarView()
        for scalar in text.unicodeScalars.prefix(limit * 4) {
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: line.append(" ")
            // Joins the parts of one emoji.
            case .format where scalar.value != 0x200D: break
            default: line.append(scalar)
            }
        }
        let whole = String(line).split(separator: " ").joined(separator: " ")
        return whole.count > limit || text.unicodeScalars.count > limit * 4 ? whole.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…" : whole
    }
}
