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
        if let words = withoutTags(text) {
            text = words
            for (code, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
                text = text.replacing(code, with: character)
            }
        }
        // Google adds a block about the call, between two lines of signs. Join is a button here.
        text = text.replacing(#/-::~[:~]+::-.*?(?:-::~[:~]+::-|…$)/#.dotMatchesNewlines(), with: "")
        return withoutGaps(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let pageTags: Set<String> = ["br", "p", "a", "b", "i", "u", "ul", "ol", "li", "div", "span", "html"]

    /// nil when the text is not a web page. One pass: whoever sends the invitation writes this, and a pattern
    /// would look through the rest again for each tag that never ends.
    private static func withoutTags(_ text: String) -> String? {
        var result = "", rest = text[...], isPage = false
        var link: (address: String, name: String)?
        func add(_ words: some StringProtocol) {
            if link == nil { result += words } else { link?.name += words }
        }
        while let start = rest.firstIndex(of: "<") {
            add(rest[..<start])
            let inside = rest[start...].dropFirst(), closes = inside.first == "/"
            let name = (closes ? inside.dropFirst() : inside).prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }.lowercased()
            guard name.first?.isLetter == true else {
                add("<")
                rest = inside
                continue
            }
            guard let end = inside.firstIndex(of: ">") else {
                // A tag that a cut left open.
                rest = text.hasSuffix("…") ? "…" : rest[start...]
                break
            }
            isPage = isPage || !closes && pageTags.contains(name)
            rest = inside[end...].dropFirst()
            switch (name, closes) {
            case ("a", false): if link == nil { link = address(in: inside[..<end]).map { ($0, "") } }
            case ("a", true):
                guard let done = link else { break }
                link = nil
                add(done.name.isEmpty || done.name == done.address ? done.address : "\(done.name) (\(done.address))")
            case ("li", false): add("\n- ")
            case ("br", false), ("p", true), ("div", true), ("ul", true), ("ol", true): add("\n")
            default: break
            }
        }
        return isPage ? result + (link?.name ?? "") + rest : nil
    }

    private static func address(in tag: Substring) -> String? {
        guard let start = tag.range(of: "href=\"", options: .caseInsensitive)?.upperBound, let end = tag[start...].firstIndex(of: "\"") else { return nil }
        return String(tag[start..<end])
    }

    /// Any number of empty lines becomes one.
    private static func withoutGaps(_ text: String) -> String {
        var result = "", rest = text[...]
        while let start = rest.firstIndex(where: \.isWhitespace) {
            let next = rest[start...].drop(while: \.isWhitespace), gap = rest[start..<next.startIndex]
            result += rest[..<start]
            result += gap.filter(\.isNewline).count > 1 ? "\n\n" : gap
            rest = next
        }
        return result + rest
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
