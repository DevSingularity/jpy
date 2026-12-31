import Foundation

/// The fitting thing to do with what was copied just now. Most copies have none.
enum CopiedOffer {
    /// Later than this it is about something else.
    static let freshness: TimeInterval = 5 * 60
    private static let longest = 160

    static func item(for copy: ClipboardItem?, at now: Date, acting: Set<ActivityID>, calendar: Calendar = .current) -> QuickItem? {
        guard let copy, copy.kind == .text, !copy.isTruncated, (0..<freshness).contains(now.timeIntervalSince(copy.date)) else { return nil }
        let lines = copy.text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let text = lines.joined(separator: " ")
        guard !text.isEmpty, text.count <= longest, lines.count <= 4, !text.contains(code) else { return nil }
        if isAddress(copy.text) { return QuickItem(content: .link(.maps, query: lines.joined(separator: ", ").replacing(",,", with: ",")), isFallback: true) }
        guard acting.contains(.calendar), isEvent(text, at: now, calendar: calendar) else { return nil }
        return QuickItem(content: .action(.eventDraft(text)))
    }

    /// Program text, logs and web addresses are full of numbers that look like times.
    private static let code = #/[{}<>;=\\|_$\[\]]|://|\d:\d\d:\d\d/#
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue)

    /// The copy is an address, not a letter that has one in it.
    private static func isAddress(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), all = NSRange(text.startIndex..., in: text)
        guard let found = detector?.firstMatch(in: text, range: all), found.addressComponents?[.street] != nil else { return false }
        return found.range.length * 10 >= all.length * 7
    }

    /// It has a name and a day or time to come.
    private static func isEvent(_ text: String, at now: Date, calendar: Calendar) -> Bool {
        guard let event = QuickAdd.parse(text, on: now, now: now, calendar: calendar), event.title != text, event.title.filter(\.isLetter).count > 2 else { return false }
        let start = event.isAllDay ? calendar.startOfDay(for: now) : now
        return event.start >= start && event.start < now + 2 * 366 * 86_400
    }
}

extension QuickLink {
    /// Opens the Maps app, not a website.
    static let maps = QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000005")!, name: "Maps", address: "maps://?q={query}")
}
