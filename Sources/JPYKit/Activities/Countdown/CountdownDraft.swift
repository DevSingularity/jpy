import Foundation

/// What is being added or changed. Typing sets everything, and what is picked by hand wins.
struct CountdownDraft: Equatable {
    /// The one being changed. Its name is taken as it is, because its day is already known.
    private(set) var original: CountdownItem?
    var text = ""
    var pickedDay: WallDay?
    var pickedIcon: String?
    var pickedRepeats: Bool?
    var pickedCountsUp: Bool?
    var tint = CountdownTint.yellow

    init() {}

    init(editing item: CountdownItem) {
        original = item
        text = item.title
        pickedDay = item.day
        pickedIcon = item.icon
        pickedRepeats = item.repeats
        pickedCountsUp = item.countsUp
        tint = item.tint
    }

    func item(today: WallDay, locale: Locale = .current) -> CountdownItem? {
        let phrase = phrase(today: today, locale: locale)
        guard !phrase.title.isEmpty, let day = pickedDay ?? phrase.day else { return nil }
        let repeats = pickedRepeats ?? phrase.repeats
        var item = original ?? CountdownItem(title: "", day: day, added: today)
        if let original, original.day != day { item.added = min(original.added, today) }
        item.title = phrase.title
        item.countsYears = pickedDay == nil ? phrase.hasYear && day < today : original?.day == day ? item.countsYears : day < today
        // Without a year the coming leap day would skip the years in between.
        item.day = repeats && !item.countsYears && day.month == 2 && day.day == 29 && day > today ? day.adding(-4, .year) : day
        item.repeats = repeats
        item.countsUp = !repeats && (pickedCountsUp ?? (pickedDay.map { $0 < today } ?? phrase.countsUp))
        item.icon = phrase.emoji ?? pickedIcon ?? CountdownIcon.suggested(for: phrase.title) ?? CountdownIcon.standard
        item.tint = tint
        return item
    }

    /// The date to show in the picker, typed or picked.
    func day(today: WallDay, locale: Locale = .current) -> WallDay? { pickedDay ?? phrase(today: today, locale: locale).day }

    private func phrase(today: WallDay, locale: Locale) -> CountdownPhrase {
        let phrase = CountdownPhrase(text, today: today, locale: locale)
        guard original != nil else { return phrase }
        var literal = CountdownPhrase("", today: today, locale: locale)
        literal.emoji = phrase.emoji
        literal.title = phrase.emoji.map { text.replacingOccurrences(of: $0, with: "") } ?? text
        literal.title = literal.title.trimmingCharacters(in: .whitespaces)
        return literal
    }
}
