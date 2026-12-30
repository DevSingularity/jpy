import Foundation

struct EventGuest: Equatable, Sendable {
    enum Answer: CaseIterable, Sendable {
        case yes, maybe, none, no

        var name: String {
            switch self {
            case .yes: "Going"
            case .maybe: "Maybe"
            case .none: "No answer yet"
            case .no: "Not going"
            }
        }
    }

    var name: String
    var answer: Answer

    /// "Going: You, Ana", one line for each answer somebody gave.
    static func lines(_ guests: [EventGuest], limit: Int = 8) -> [String] {
        Answer.allCases.compactMap { answer in
            let names = guests.filter { $0.answer == answer }.map(\.name)
            guard !names.isEmpty else { return nil }
            let more = names.count - limit
            return "\(answer.name): \(names.prefix(limit).joined(separator: ", "))" + (more > 0 ? " and \(more) more" : "")
        }
    }
}

extension CalendarEvent {
    /// A text to send to whoever is waiting.
    func lateText(minutes: Int) -> String { "I am running about \(minutes) minutes late for \(title). Sorry!" }

    /// The first line of its note. With the date, so each day of a series has its own.
    func noteHeading(calendar: Calendar, locale: Locale = .current) -> String {
        let name = title.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(60)
        return "\(name), \(start.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).day().month(.wide).year()))"
    }

    /// Worth offering from an hour before the start until the end.
    func canBeLate(at now: Date) -> Bool { !isAllDay && !isDeclined && !isUnanswered && start - 3600 <= now && now < end }

    /// Where it is, on one line. A link to the call is not a place.
    var shownPlace: String? {
        guard let place else { return nil }
        let line = place.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
        return line.isEmpty || (!line.contains(" ") && line.contains("://")) ? nil : line
    }

    /// The part to walk to, without the street and the city.
    var shortPlace: String? {
        shownPlace.flatMap { $0.split(separator: ",").first }.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
    }
}

extension CalendarEvent {
    /// The time, with the date when it is not all on the day that is shown beside it.
    func when(seenFrom day: Date, calendar: Calendar, locale: Locale = .current) -> String {
        func date(_ date: Date) -> String {
            date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.abbreviated))
        }
        func time(_ date: Date) -> String {
            date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        }
        // An end at midnight belongs to the day before.
        let last = max(start, end - 1)
        guard calendar.isDate(start, inSameDayAs: last) else {
            return isAllDay ? "\(date(start)) to \(date(last))" : "\(date(start)), \(time(start)) to \(date(end)), \(time(end))"
        }
        let text = DaySchedule(day: start, events: [self], calendar: calendar).timeText(for: self, locale: locale, timeZone: calendar.timeZone)
        return calendar.isDate(start, inSameDayAs: day) ? text : "\(date(start)), \(text)"
    }
}

extension CalendarEvent {
    /// "16:00–17:00 in New York", for one that was planned on another clock.
    func plannedTime(here: Calendar, locale: Locale = .current) -> String? {
        guard !isAllDay, let zone, zone.identifier.contains("/"), !zone.identifier.hasPrefix("Etc/"),
              zone.secondsFromGMT(for: start) != here.timeZone.secondsFromGMT(for: start) else { return nil }
        var there = here
        there.timeZone = zone
        return "\(when(seenFrom: start, calendar: there, locale: locale)) in \(ClockZones.displayCity(for: zone.identifier))"
    }

    /// What is still open about an invitation, for a row.
    var openAnswer: String? {
        switch answer {
        case .maybe: "Maybe"
        case .some(.none): "Not answered"
        default: nil
        }
    }
}

/// Notes as people meant them. Some calendars store HTML.
enum EventNotes {
    /// The start of a very long note, up to a whole word, as half a link would open another page.
    static func cut(_ text: String) -> String {
        let start = text.prefix(4000)
        guard start.endIndex < text.endIndex else { return text }
        return (start.lastIndex(where: \.isWhitespace).map { start[...$0] } ?? start) + "…"
    }

    static func plain(_ text: String) -> String {
        var text = text
        if text.contains(#/<(?:br|p|a|b|i|u|ul|ol|li|div|span|html)\b[^>]*>/#.ignoresCase()) {
            text = text.replacing(#/<a\b[^>]*?href="([^"]*)"[^>]*>(.*?)</a>/#.ignoresCase().dotMatchesNewlines()) { match in
                let (link, name) = (String(match.output.1), String(match.output.2))
                return name.isEmpty || name == link ? link : "\(name) (\(link))"
            }
            text = text.replacing(#/<li\b[^>]*>/#.ignoresCase(), with: "\n- ")
                .replacing(#/<br\b[^>]*>|</(?:p|div|ul|ol)>/#.ignoresCase(), with: "\n")
                .replacing(#/</?[a-z][^>]*>/#.ignoresCase(), with: "")
                // A tag that a cut left open.
                .replacing(#/</?[a-z][^>]*…$/#.ignoresCase(), with: "…")
            for (code, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
                text = text.replacing(code, with: character)
            }
        }
        // Google adds a block about the call, between two lines of signs. Join is a button here.
        text = text.replacing(#/-::~[:~]+::-.*?(?:-::~[:~]+::-|…$)/#.dotMatchesNewlines(), with: "")
        return text.replacing(#/\s*\n\s*\n\s*/#, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Only web and mail links can be clicked, so a note never opens anything else.
    static func linked(_ text: String) -> AttributedString {
        let result = NSMutableAttributedString(string: text)
        for match in detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
            guard let url = match.url, ["https", "http", "mailto"].contains(url.scheme?.lowercased()) else { continue }
            result.addAttribute(.link, value: url, range: match.range)
        }
        return AttributedString(result)
    }
}
