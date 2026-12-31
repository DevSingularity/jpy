import Foundation

/// "time in tokyo", "3pm london in tokyo" and "days until 25 december".
struct TimeAnswer {
    var now: Date
    var zone = TimeZone.current
    var locale = Locale.current

    private static let zones: [String: String] = {
        var zones: [String: String] = [:]
        for identifier in TimeZone.knownTimeZoneIdentifiers {
            guard let city = identifier.split(separator: "/").last else { continue }
            zones[city.replacingOccurrences(of: "_", with: " ").lowercased()] = identifier
        }
        let extra = [
            "san francisco": "America/Los_Angeles", "seattle": "America/Los_Angeles", "la": "America/Los_Angeles", "california": "America/Los_Angeles",
            "nyc": "America/New_York", "boston": "America/New_York", "washington": "America/New_York", "miami": "America/New_York",
            "austin": "America/Chicago", "dallas": "America/Chicago", "delhi": "Asia/Kolkata", "new delhi": "Asia/Kolkata",
            "mumbai": "Asia/Kolkata", "bangalore": "Asia/Kolkata", "india": "Asia/Kolkata", "kathmandu": "Asia/Kathmandu",
            "beijing": "Asia/Shanghai", "china": "Asia/Shanghai", "japan": "Asia/Tokyo", "uk": "Europe/London", "germany": "Europe/Berlin",
            "munich": "Europe/Berlin", "barcelona": "Europe/Madrid", "milan": "Europe/Rome", "geneva": "Europe/Zurich", "utc": "UTC", "gmt": "GMT",
        ]
        return zones.merging(extra) { _, new in new }
    }()

    func answer(_ text: String) -> QuickAnswer? {
        let text = text.lowercased().split(separator: " ").joined(separator: " ")
        return daysUntil(text) ?? shifted(text) ?? zoneTime(text)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = locale
        return calendar
    }

    /// The next time a clock says so: "18:00", "6:30 pm", "6" or "midnight". Without am or pm, "6" is whichever six comes first.
    func next(_ text: String) -> Date? {
        let text = text.lowercased().filter { !$0.isWhitespace }, named = ["noon": 12, "midnight": 0]
        let bare = Int(text).flatMap { text.count <= 2 && (0..<24).contains($0) ? $0 : nil }
        guard let time = (named[text] ?? bare).map({ (hour: $0, minute: 0) }) ?? clock(text) else { return nil }
        let isOpen = named[text] == nil && !text.hasSuffix("m") && (1...12).contains(time.hour) && (bare != nil || !ClockFormat.systemUses24Hour(locale: locale))
        return (isOpen ? [time.hour % 12, time.hour % 12 + 12] : [time.hour])
            .compactMap { calendar.nextDate(after: now, matching: DateComponents(hour: $0, minute: time.minute), matchingPolicy: .nextTime) }.min()
    }

    // MARK: Zones

    private func zoneTime(_ text: String) -> QuickAnswer? {
        for lead in ["time in ", "what time is it in ", "now in "] where text.hasPrefix(lead) {
            return place(String(text.dropFirst(lead.count))).map { time(now, in: $0, question: "Now") }
        }
        if text.hasSuffix(" time"), let place = place(String(text.dropLast(5))) { return time(now, in: place, question: "Now") }
        let words = text.split(separator: " ", maxSplits: 1).map(String.init)
        guard words.count == 2 else { return nil }
        // "3 pm" and "3pm" are the same time.
        let spaced = words[1].hasPrefix("am ") || words[1].hasPrefix("pm ")
        guard let clock = clock(spaced ? words[0] + words[1].prefix(2) : words[0]) else { return nil }
        let rest = spaced ? String(words[1].dropFirst(3)) : words[1]
        if rest.hasPrefix("in "), let target = place(String(rest.dropFirst(3))) { return moment(clock, from: nil, to: target) }
        for separator in [" in ", " to "] {
            guard let range = rest.range(of: separator) else { continue }
            if let source = place(String(rest[..<range.lowerBound])), let target = place(String(rest[range.upperBound...])) {
                return moment(clock, from: source, to: target)
            }
        }
        return place(rest).flatMap { moment(clock, from: $0, to: nil) }
    }

    private typealias Place = (name: String, zone: TimeZone)

    private func place(_ name: String) -> Place? {
        guard let identifier = Self.zones[name], let zone = TimeZone(identifier: identifier) else { return nil }
        return (name.count <= 3 ? name.uppercased() : name.capitalized, zone)
    }

    private func clock(_ text: String) -> (hour: Int, minute: Int)? {
        let suffix = text.hasSuffix("am") ? "am" : text.hasSuffix("pm") ? "pm" : nil
        let parts = (suffix == nil ? text[...] : text.dropLast(2)).split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count <= 2, suffix != nil || parts.count == 2, let first = parts[0], let minute = parts.count == 2 ? parts[1] : 0,
              (0..<60).contains(minute) else { return nil }
        guard let suffix else { return (0..<24).contains(first) ? (first, minute) : nil }
        guard (1...12).contains(first) else { return nil }
        return (first % 12 + (suffix == "pm" ? 12 : 0), minute)
    }

    private func moment(_ clock: (hour: Int, minute: Int), from source: Place?, to target: Place?) -> QuickAnswer? {
        var calendar = calendar
        calendar.timeZone = source?.zone ?? zone
        guard let date = calendar.date(bySettingHour: clock.hour, minute: clock.minute, second: 0, of: now) else { return nil }
        let origin = style(source?.zone ?? zone, date) + " in " + (source?.name ?? "your time")
        return time(date, in: target ?? ("Your time", zone), question: source == nil ? style(zone, date) + " your time" : origin)
    }

    private func style(_ zone: TimeZone, _ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = zone
        return date.formatted(style)
    }

    private func time(_ date: Date, in place: Place, question: String) -> QuickAnswer {
        var day = Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide)
        day.timeZone = place.zone
        let result = style(place.zone, date)
        return QuickAnswer(symbol: "globe", question: question, result: result, copy: result, note: "\(place.name), \(date.formatted(day))")
    }

    // MARK: Dates

    private func daysUntil(_ text: String) -> QuickAnswer? {
        for lead in ["days until ", "days till ", "days to "] where text.hasPrefix(lead) {
            guard let target = date(String(text.dropFirst(lead.count))),
                  let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: target).day else { return nil }
            let length = abs(days) == 1 ? "1 day" : "\(abs(days)) days"
            return QuickAnswer(symbol: "calendar", question: "\(days < 0 ? "Since" : "Until") \(long(target))", result: days < 0 ? length + " ago" : length,
                               copy: "\(abs(days))", note: long(target))
        }
        return nil
    }

    /// "in 3 weeks", "30 days from now", "2 months ago".
    private func shifted(_ text: String) -> QuickAnswer? {
        var words = text.split(separator: " ").map(String.init)
        var sign = 1
        if words.first == "in" { words.removeFirst() }
        else if words.suffix(2) == ["from", "now"] || words.suffix(2) == ["from", "today"] { words.removeLast(2) }
        else if words.last == "ago" { words.removeLast(); sign = -1 }
        else { return nil }
        guard words.count == 2, let count = Int(words[0]), (0...100_000).contains(count) else { return nil }
        let units: [String: Calendar.Component] = ["day": .day, "week": .weekOfYear, "month": .month, "year": .year]
        let name = words[1].hasSuffix("s") ? String(words[1].dropLast()) : words[1]
        guard let unit = units[name], let date = calendar.date(byAdding: unit, value: count * sign, to: now) else { return nil }
        let result = long(date)
        return QuickAnswer(symbol: "calendar", question: text.prefix(1).uppercased() + text.dropFirst(), result: result, copy: result, note: weekday(date))
    }

    private func date(_ text: String) -> Date? {
        let year = calendar.component(.year, from: now)
        let words = text.split(whereSeparator: { " ,".contains($0) }).map(String.init)
        let named = ["christmas": (12, 25), "new year": (1, 1)]
        let parts: (month: Int, day: Int, year: Int?)
        if let match = named[text] { parts = (match.0, match.1, nil) } else {
            let texts = text.split(separator: "-"), iso = texts.compactMap { Int($0) }
            if texts.count == 3, iso.count == 3, texts[0].count == 4 { parts = (iso[1], iso[2], iso[0]) } else {
                let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
                guard (2...3).contains(words.count),
                      let month = words.prefix(2).compactMap({ word in months.firstIndex { word.count >= 3 && $0.hasPrefix(word) } }).first,
                      let day = words.prefix(2).compactMap({ $0.wholeMatch(of: #/(\d{1,2})(?:st|nd|rd|th)?/#).flatMap { Int($0.1) } }).first,
                      words.count == 2 || [2, 4].contains(words[2].count) && Int(words[2]) != nil else { return nil }
                parts = (month + 1, day, words.count == 3 ? Int(words[2].count == 2 ? "20" + words[2] : words[2]) : nil)
            }
        }
        func make(_ year: Int) -> Date? {
            let components = DateComponents(year: year, month: parts.month, day: parts.day)
            guard year > 0, let date = calendar.date(from: components), calendar.component(.day, from: date) == parts.day,
                  calendar.component(.month, from: date) == parts.month else { return nil }
            return date
        }
        if let year = parts.year { return make(year) }
        // 29 February can be eight years away.
        return (year...year + 8).lazy.compactMap(make).first { $0 >= calendar.startOfDay(for: now) }
    }

    private func long(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: locale).day().month(.wide).year()
        style.timeZone = zone
        return date.formatted(style)
    }

    private func weekday(_ date: Date) -> String {
        var style = Date.FormatStyle(locale: locale).weekday(.wide)
        style.timeZone = zone
        return date.formatted(style)
    }
}
