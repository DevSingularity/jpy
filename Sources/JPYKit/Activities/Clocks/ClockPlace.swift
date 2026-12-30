import Foundation

/// Minutes after midnight. An end before the start runs past midnight, equal ends mean no working hours.
struct WorkingHours: Codable, Hashable {
    var start = 9 * 60
    var end = 17 * 60

    static let off = WorkingHours(start: 0, end: 0)

    var isOff: Bool { start == end }

    func contains(minute: Int) -> Bool {
        start <= end ? minute >= start && minute < end : minute >= start || minute < end
    }
}

/// One clock. Optional values were never changed by the person, so better defaults can still reach them.
struct ClockPlace: Codable, Equatable, Identifiable {
    var zone: String
    /// The city that was picked, which is often not the one the time zone is named after.
    var city: String
    var name: String?
    var label: String?
    var hours: WorkingHours?

    var id: String { "\(zone)/\(city)" }
    var timeZone: TimeZone { TimeZone(identifier: zone) ?? .gmt }
    var workingHours: WorkingHours { hours ?? WorkingHours() }
    var customName: String? { name?.trimmed }
    var displayName: String { customName ?? city }
    var closedLabel: String { label?.trimmed ?? ClockLabel.automatic(name: customName, city: city) }

    /// "in New York", but "for Mum".
    var phrase: String { customName.map { "for \($0)" } ?? "in \(city)" }

    init(zone: String, city: String? = nil, name: String? = nil, label: String? = nil, hours: WorkingHours? = nil) {
        self.zone = zone
        self.city = city ?? ClockZones.displayCity(for: zone)
        self.name = name
        self.label = label
        self.hours = hours
    }
}

enum ClockLabel {
    static let limit = 5

    private static let known = [
        "New York": "NYC", "Washington": "DC", "Philadelphia": "PHL", "Dallas": "DFW", "Dubai": "DXB", "Tokyo": "TYO",
        "Beijing": "PEK", "Ho Chi Minh City": "HCMC", "Bengaluru": "BLR", "Kathmandu": "KTM", "Mexico City": "CDMX",
    ]

    static func automatic(name: String?, city: String) -> String {
        if name == nil, let code = known[city] { return code }
        let words = (name ?? city).split { !$0.isLetter && !$0.isNumber }
        let short = words.count > 1 ? String(words.prefix(3).compactMap(\.first)) : String((words.first ?? "").prefix(3))
        return short.uppercased()
    }

    static func clean(_ text: String) -> String { String(text.prefix(limit)) }
}

/// What one side of the camera shows. Stored as plain text.
enum ClosedSlot: RawRepresentable, Codable, Hashable {
    case automatic, nothing, you
    case place(String)

    private static let prefix = "place:"

    init?(rawValue: String) {
        switch rawValue {
        case "nothing": self = .nothing
        case "you": self = .you
        case let raw where raw.hasPrefix(Self.prefix): self = .place(String(raw.dropFirst(Self.prefix.count)))
        default: self = .automatic
        }
    }

    var rawValue: String {
        switch self {
        case .automatic: "automatic"
        case .nothing: "nothing"
        case .you: "you"
        case .place(let id): Self.prefix + id
        }
    }

    /// Automatic sides take the first clocks nobody else shows. A removed clock counts as automatic.
    static func resolve(_ slots: [ClosedSlot], places: [ClockPlace]) -> [ClosedSlot] {
        let ids = places.map(\.id)
        let known = slots.map { slot in
            if case .place(let id) = slot, !ids.contains(id) { return ClosedSlot.automatic }
            return slot
        }
        var spare = ids.map(ClosedSlot.place).filter { !known.contains($0) }[...]
        return known.compactMap { slot in
            switch slot {
            case .automatic: spare.popFirst()
            case .nothing: nil
            case .you, .place: slot
            }
        }
    }
}

extension String {
    /// nil when there is nothing but spaces.
    var trimmed: String? {
        let text = trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
