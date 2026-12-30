import Foundation

/// What people can change about Countdown. Every value needs a default.
struct CountdownOptions: Codable, Equatable {
    enum Style: String, Codable, CaseIterable { case days, weeks, weekdays }
    enum Sort: String, Codable, CaseIterable { case date, hand }
    enum Page: String, Codable, CaseIterable { case dates, passed }

    var style = Style.days
    var hoursOnLastDay = true
    var sort = Sort.date
    var keepsPast = false
    var page = Page.dates
    var closed = ClosedCountdown.next
    var remindsDayBefore = true
}

/// What the closed notch says. Stored as plain text.
enum ClosedCountdown: RawRepresentable, Codable, Hashable {
    case next, month, year
    case item(UUID)

    init?(rawValue: String) {
        switch rawValue {
        case "month": self = .month
        case "year": self = .year
        default: self = UUID(uuidString: rawValue).map(Self.item) ?? .next
        }
    }

    var rawValue: String {
        switch self {
        case .next: "next"
        case .month: "month"
        case .year: "year"
        case .item(let id): id.uuidString
        }
    }
}
