import SwiftUI

enum CountdownTint: String, Codable, CaseIterable {
    case yellow, orange, red, violet, blue, cyan, green

    var color: Color {
        switch self {
        case .yellow: Theme.yellow
        case .orange: Theme.orange
        case .red: Theme.red
        case .violet: Theme.violet
        case .blue: Theme.blue
        case .cyan: Theme.cyan
        case .green: Theme.green
        }
    }
}

struct CountdownItem: Equatable, Identifiable {
    var id = UUID()
    var title: String
    var day: WallDay
    /// Where the progress line starts.
    var added: WallDay
    var repeats = false
    /// Counts up from the day, for a streak.
    var countsUp = false
    /// The year is part of it, so a birthday can say how many years.
    var countsYears = false
    /// An emoji or the name of a symbol.
    var icon = CountdownIcon.standard
    var tint = CountdownTint.yellow
}

extension CountdownItem: Codable {
    /// Only the name and the day are required, so files from any version load.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decode(String.self, forKey: .title)
        day = try values.decode(WallDay.self, forKey: .day)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        added = try values.decodeIfPresent(WallDay.self, forKey: .added) ?? day
        repeats = try values.decodeIfPresent(Bool.self, forKey: .repeats) ?? false
        countsUp = try values.decodeIfPresent(Bool.self, forKey: .countsUp) ?? false
        countsYears = try values.decodeIfPresent(Bool.self, forKey: .countsYears) ?? false
        icon = try values.decodeIfPresent(String.self, forKey: .icon) ?? CountdownIcon.standard
        tint = (try? values.decode(CountdownTint.self, forKey: .tint)) ?? .yellow
    }
}

extension CountdownItem {
    enum Status: Equatable {
        case until(Int)
        case today
        /// The first day is day 1.
        case since(day: Int)
        case over(Int)
    }

    /// The day itself, or the coming one for something that returns every year.
    func target(today: WallDay) -> WallDay {
        guard repeats, day < today else { return day }
        let thisYear = day.inYear(today.year)
        return thisYear < today ? day.inYear(today.year + 1) : thisYear
    }

    func status(today: WallDay) -> Status {
        let days = target(today: today).number - today.number
        if days > 0 { return .until(days) }
        if countsUp, !repeats { return .since(day: 1 - days) }
        return days == 0 ? .today : .over(-days)
    }

    /// From the day it was added, or from the last time it came round. nil when there is nothing to wait for.
    func progress(today: WallDay) -> Double? {
        switch status(today: today) {
        case .since, .over: return nil
        case .today: return 1
        case .until(let left):
            let target = target(today: today)
            let last = target.inYear(target.year - 1)
            let start = repeats ? max(added, last) : added
            let total = target.number - start.number
            return total > 0 ? min(max(1 - Double(left) / Double(total), 0), 1) : 0
        }
    }

    func years(today: WallDay) -> Int? {
        guard repeats, countsYears else { return nil }
        let years = target(today: today).year - day.year
        return years > 0 ? years : nil
    }

    static func arranged(_ items: [CountdownItem], today: WallDay, options: CountdownOptions) -> [CountdownItem] {
        let shown = items.filter { item in
            if case .over = item.status(today: today) { return options.keepsPast }
            return true
        }
        guard options.sort == .date else { return shown }
        // What is coming, then what is running, then what is over. The nearest first in each.
        func rank(_ item: CountdownItem) -> (Int, Int) {
            switch item.status(today: today) {
            case .today: (0, 0)
            case .until(let days): (0, days)
            case .since(let day): (1, day)
            case .over(let days): (2, days)
            }
        }
        return shown.enumerated().sorted { a, b in
            let (first, second) = (rank(a.element), rank(b.element))
            return first == second ? a.offset < b.offset : first < second
        }.map(\.element)
    }
}

enum CountdownIcon {
    static let standard = "flag.checkered"
    static let choices = [standard, "airplane", "birthday.cake.fill", "paperplane.fill", "heart.fill", "gift.fill", "graduationcap.fill", "flame.fill", "house.fill"]

    static func name(of icon: String) -> String {
        ["airplane": "Trip", "birthday.cake.fill": "Birthday", "paperplane.fill": "Launch", "heart.fill": "Heart", "gift.fill": "Present",
         "graduationcap.fill": "Exam", "flame.fill": "Streak", "house.fill": "Home"][icon] ?? "Flag"
    }

    private static let words: [(icon: String, words: Set<String>)] = [
        ("birthday.cake.fill", ["birthday", "bday"]),
        ("airplane", ["trip", "flight", "holiday", "holidays", "vacation", "travel"]),
        ("paperplane.fill", ["launch", "release", "ship"]),
        ("heart.fill", ["wedding", "anniversary"]),
        ("gift.fill", ["christmas", "xmas"]),
        ("graduationcap.fill", ["exam", "exams", "graduation", "finals"]),
        ("flame.fill", ["streak"]),
        ("house.fill", ["move", "moving"]),
    ]

    static func suggested(for title: String) -> String? {
        let said = Set(title.lowercased().split { !$0.isLetter }.map(String.init))
        return words.first { !$0.words.isDisjoint(with: said) }?.icon
    }

    static func isEmoji(_ text: String) -> Bool {
        guard text.count == 1, let first = text.unicodeScalars.first else { return false }
        return first.properties.isEmoji && (text.unicodeScalars.count > 1 || first.value > 0xFF)
    }
}
