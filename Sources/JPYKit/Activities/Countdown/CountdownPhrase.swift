import Foundation

/// Reads "Lisbon 14 March", "Launch in 3 weeks" or "No sugar since 1 May".
struct CountdownPhrase: Equatable {
    var title: String
    var day: WallDay?
    var hasYear = false
    var repeats = false
    var countsUp = false
    var emoji: String?

    private static let yearly = #/(?i)\b(?:every year|each year|yearly|annually)\b/#
    private static let yearlyNames: Set<String> = ["birthday", "bday", "anniversary", "christmas"]
    private static let longestPhrase = 5

    init(_ text: String, today: WallDay, locale: Locale = .current) {
        var words = text.replacing(Self.yearly, with: " ").split(whereSeparator: \.isWhitespace).map(String.init)
        repeats = text.contains(Self.yearly)
        for edge in [words.startIndex, words.endIndex - 1] where emoji == nil && words.indices.contains(edge) {
            if CountdownIcon.isEmoji(words[edge]) { emoji = words.remove(at: edge) }
        }
        let reader = DayReader(today: today, locale: locale)
        if let (range, found) = Self.find(in: words, reader: reader) {
            words.removeSubrange(range)
            day = found.day
            hasYear = found.hasYear
            repeats = repeats || found.isEvery
            // A date that is over can only be counted up from, unless it comes back.
            countsUp = found.isSince || found.day < today
        }
        title = words.joined(separator: " ").trimmingCharacters(in: .init(charactersIn: " ,:"))
        if !countsUp || hasYear, !Self.yearlyNames.isDisjoint(with: title.lowercased().split { !$0.isLetter }.map(String.init)) { repeats = true }
        if repeats { countsUp = false }
    }

    /// The longest run of words that is a date, last one first. In the middle of a name one word is not enough.
    private static func find(in words: [String], reader: DayReader) -> (Range<Int>, DayReader.Found)? {
        for count in stride(from: min(longestPhrase, words.count), to: 0, by: -1) {
            for start in stride(from: words.count - count, through: 0, by: -1) {
                let range = start..<start + count
                let isAtEdge = start == 0 || range.upperBound == words.count
                if isAtEdge || count > 1, let found = reader.read(Array(words[range])) { return (range, found) }
            }
        }
        return nil
    }
}

/// Every word has to belong to the date.
struct DayReader {
    struct Found: Equatable {
        var day: WallDay
        var hasYear = false
        var isSince = false
        /// A day of a month, which "every" can repeat each year. Every Friday is not that.
        var isYearly = false
        var isEvery = false
    }

    let today: WallDay
    private let months: [[String]]
    private let weekdays: [[String]]
    private let isMonthFirst: Bool

    init(today: WallDay, locale: Locale) {
        self.today = today
        var local = Calendar(identifier: .gregorian), english = local
        local.locale = locale
        english.locale = Locale(identifier: "en_US")
        func names(_ path: KeyPath<Calendar, [String]>, _ index: Int) -> [String] {
            [local, english].map { $0[keyPath: path][index].lowercased().trimmingCharacters(in: .punctuationCharacters) }
        }
        months = (0..<12).map { names(\.monthSymbols, $0) + names(\.shortMonthSymbols, $0) + ($0 == 8 ? ["sept"] : []) }
        weekdays = (0..<7).map { names(\.weekdaySymbols, $0) }
        let order = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: locale) ?? "d/M"
        isMonthFirst = (order.firstIndex(of: "M") ?? order.endIndex) < (order.firstIndex(of: "d") ?? order.endIndex)
    }

    func read(_ phrase: [String]) -> Found? {
        var words = phrase.map { $0.lowercased().trimmingCharacters(in: .init(charactersIn: ",.")) }
        let isSince = words.first == "since", isEvery = words.first == "every"
        if isSince || isEvery || ["on", "by", "until", "from"].contains(words.first) { words.removeFirst() }
        let count = words.count
        words.removeAll { $0 == "of" || $0 == "the" }
        // "The Friday" is part of a name, "the 14th of March" is a date.
        guard words.count > 1 || words.count == count else { return nil }
        guard var found = day(words, isSince: isSince) else { return nil }
        found.isSince = found.isSince || isSince
        found.isEvery = isEvery && found.isYearly
        return found
    }

    private func day(_ words: [String], isSince: Bool) -> Found? {
        switch words.count {
        case 1:
            switch words[0] {
            case "today": return Found(day: today)
            case "tomorrow": return Found(day: today.adding(1))
            case "yesterday": return Found(day: today.adding(-1), isSince: true)
            default: return numeric(words[0], isSince: isSince) ?? weekday(words[0], isSince: isSince)
            }
        case 2 where words[0] == "next":
            return weekday(words[1], isSince: false)
        case 2:
            return monthDay(words[0], words[1], year: nil, isSince: isSince) ?? monthDay(words[1], words[0], year: nil, isSince: isSince)
        case 3 where words[0] == "in":
            return offset(words[1], words[2], sign: 1)
        case 3 where words[2] == "ago":
            return offset(words[0], words[1], sign: -1)
        case 3:
            guard words[2].count == 4, let year = Int(words[2]) else { return nil }
            return monthDay(words[0], words[1], year: year, isSince: isSince) ?? monthDay(words[1], words[0], year: year, isSince: isSince)
        default:
            return nil
        }
    }

    private func offset(_ amount: String, _ unit: String, sign: Int) -> Found? {
        guard let count = ["a", "an", "one"].contains(amount) ? 1 : Int(amount), (1...9999).contains(count) else { return nil }
        let day: WallDay
        switch unit {
        case "day", "days": day = today.adding(sign * count)
        case "week", "weeks": day = today.adding(sign * count * 7)
        case "month", "months": day = today.adding(sign * count, .month)
        case "year", "years" where count <= 200: day = today.adding(sign * count, .year)
        default: return nil
        }
        return Found(day: day, hasYear: true, isSince: sign < 0)
    }

    private func weekday(_ word: String, isSince: Bool) -> Found? {
        guard let index = weekdays.firstIndex(where: { $0.contains(word) }) else { return nil }
        let wait = (index + 1 - today.weekday + 6) % 7 + 1
        return Found(day: today.adding(isSince && wait < 7 ? wait - 7 : isSince ? 0 : wait))
    }

    private func monthDay(_ dayWord: String, _ monthWord: String, year: Int?, isSince: Bool) -> Found? {
        guard let month = months.firstIndex(where: { $0.contains(monthWord) }) else { return nil }
        let digits = ["st", "nd", "rd", "th"].first(where: dayWord.hasSuffix).map { String(dayWord.dropLast($0.count)) } ?? dayWord
        guard let day = Int(digits.trimmingCharacters(in: .init(charactersIn: "."))) else { return nil }
        return resolve(year: year, month: month + 1, day: day, isSince: isSince)
    }

    /// 2027-03-14, 14/3, 14.3.2027 or 3/14, in the order this Mac writes dates.
    private func numeric(_ word: String, isSince: Bool) -> Found? {
        guard let separator = word.first(where: { "-/.".contains($0) }) else { return nil }
        let texts = word.split(separator: separator, omittingEmptySubsequences: false)
        let parts = texts.compactMap { Int($0) }
        guard parts.count == texts.count else { return nil }
        if parts.count == 3, texts[0].count == 4 { return resolve(year: parts[0], month: parts[1], day: parts[2], isSince: isSince) }
        guard separator != "-", parts.count == 3 || parts.count == 2 && separator == "/" else { return nil }
        let (day, month) = isMonthFirst && separator == "/" ? (parts[1], parts[0]) : (parts[0], parts[1])
        let year = parts.count == 3 ? parts[2] + (texts[2].count == 2 ? 2000 : 0) : nil
        return resolve(year: year, month: month, day: day, isSince: isSince)
    }

    /// Without a year it is the coming one, or the last one after "since". 29 February waits for a leap year.
    private func resolve(year: Int?, month: Int, day: Int, isSince: Bool) -> Found? {
        if let year { return year >= 1900 ? WallDay(year, month, day).map { Found(day: $0, hasYear: true, isYearly: true) } : nil }
        let years = (0...8).map { today.year + (isSince ? -$0 : $0) }
        return years.lazy.compactMap { WallDay($0, month, day) }.first { isSince ? $0 <= today : $0 >= today }.map { Found(day: $0, isYearly: true) }
    }
}
