import Foundation

/// A date on the wall calendar, without a time zone. A birthday stays on its day wherever the Mac travels.
struct WallDay: Hashable, Comparable {
    var year: Int
    var month: Int
    var day: Int

    /// Counting in UTC keeps daylight saving out of the arithmetic.
    private static let utc = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// nil for a day that does not exist, such as 30 February.
    init?(_ year: Int, _ month: Int, _ day: Int) {
        guard (1...9999).contains(year), (1...31).contains(day), DateComponents(calendar: Self.utc, year: year, month: month, day: day).isValidDate else { return nil }
        (self.year, self.month, self.day) = (year, month, day)
    }

    init(_ date: Date, in zone: TimeZone) {
        var calendar = Self.utc
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        (year, month, day) = (parts.year!, parts.month!, parts.day!)
    }

    private var noon: Date { Self.utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }

    /// Days since a fixed day, so two of these subtract into a distance.
    var number: Int { Int((noon.timeIntervalSince1970 / 86_400).rounded(.down)) }
    /// 1 is Sunday, as in Calendar.
    var weekday: Int { Self.utc.component(.weekday, from: noon) }

    func adding(_ amount: Int, _ unit: Calendar.Component = .day) -> WallDay {
        WallDay(Self.utc.date(byAdding: unit, value: amount, to: noon) ?? noon, in: .gmt)
    }

    /// The same day in another year. 29 February falls on the 28th when there is none.
    func inYear(_ year: Int) -> WallDay { WallDay(year, month, day) ?? WallDay(year, month, 28) ?? self }

    /// The first moment of the day, which is not always midnight where clocks change at night.
    func start(in zone: TimeZone) -> Date {
        var calendar = Self.utc
        calendar.timeZone = zone
        let middle = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? noon
        return calendar.startOfDay(for: middle)
    }

    /// "Sun, Mar 14", with the year when it is not this one.
    func text(today: WallDay, locale: Locale) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        if year != today.year { style = .dateTime.month(.abbreviated).day().year() }
        style.timeZone = .gmt
        // Dates are typed in this calendar, so they are shown in it too.
        style.calendar = Self.utc
        return noon.formatted(style.locale(locale))
    }

    static func < (a: WallDay, b: WallDay) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
}

extension WallDay: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let parts = try container.decode(String.self).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let day = WallDay(parts[0], parts[1], parts[2]) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a date")
        }
        self = day
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(String(format: "%04d-%02d-%02d", year, month, day))
    }
}
