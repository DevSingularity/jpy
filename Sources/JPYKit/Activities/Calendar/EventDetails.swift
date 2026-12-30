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

    /// Worth offering from an hour before the start until the end.
    func canBeLate(at now: Date) -> Bool { !isAllDay && !isDeclined && start - 3600 <= now && now < end }

    /// Where it is, on one line. A link to the call is not a place.
    var shownPlace: String? {
        guard let place else { return nil }
        let line = place.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
        return line.isEmpty || (!line.contains(" ") && line.contains("://")) ? nil : line
    }
}

/// Notes as people meant them. Some calendars store HTML.
enum EventNotes {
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
            for (code, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
                text = text.replacing(code, with: character)
            }
        }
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
