import Foundation

/// How a distance reads: big numbers with their units, or a single word.
struct CountdownCount: Equatable {
    struct Part: Equatable {
        var value: String
        var unit: String
    }

    /// Stands before the number: "Day 42".
    var lead: String?
    var parts: [Part] = []
    /// "Today", instead of a number.
    var word: String?
    /// For beside the camera: "12d".
    var short: String

    var text: String { ([lead, word].compactMap { $0 } + parts.map { "\($0.value) \($0.unit)" }).joined(separator: " ").trimmingCharacters(in: .whitespaces) }

    init(lead: String? = nil, parts: [Part] = [], word: String? = nil, short: String) {
        (self.lead, self.parts, self.word, self.short) = (lead, parts, word, short)
    }

    /// `hours` is what is left of the last day before the date, when it should be said that way.
    init(_ item: CountdownItem, today: WallDay, style: CountdownOptions.Style, hours: Int?, weekend: Set<Int>) {
        switch item.status(today: today) {
        case .today:
            self.init(word: "Today", short: "Today")
        case .since(let day):
            self.init(lead: "Day", parts: [Part(value: day.formatted(), unit: "")], short: "Day \(day)")
        case .over(let days):
            self.init(parts: [Part(value: days.formatted(), unit: days == 1 ? "day ago" : "days ago")], short: "\(days)d ago")
        case .until(let days):
            if days == 1, let hours {
                self.init(parts: [Self.part(hours, "hour")], short: "1d")
                return
            }
            switch style {
            case .days:
                self.init(parts: [Self.part(days, "day")], short: "\(days)d")
            case .weeks where days >= 7:
                let (weeks, rest) = days.quotientAndRemainder(dividingBy: 7)
                self.init(parts: [Self.part(weeks, "week")] + (rest > 0 ? [Self.part(rest, "day")] : []),
                          short: "\(weeks)w" + (rest > 0 ? " \(rest)d" : ""))
            case .weeks:
                self.init(parts: [Self.part(days, "day")], short: "\(days)d")
            case .weekdays:
                let count = Self.weekdays(from: today, count: days, weekend: weekend)
                self.init(parts: [Self.part(count, "weekday")], short: "\(count)d")
            }
        }
    }

    /// Working days left before the date, today included.
    static func weekdays(from today: WallDay, count days: Int, weekend: Set<Int>) -> Int {
        let first = today.weekday
        let rest = (0..<days % 7).filter { !weekend.contains((first - 1 + $0) % 7 + 1) }.count
        return days / 7 * (7 - weekend.count) + rest
    }

    private static func part(_ value: Int, _ unit: String) -> Part { Part(value: value.formatted(), unit: value == 1 ? unit : unit + "s") }
}
