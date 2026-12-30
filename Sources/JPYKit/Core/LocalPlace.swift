import Foundation

extension Place {
    static let sanFrancisco = Place(name: "San Francisco", region: "California", latitude: 37.7749, longitude: -122.4194)

    /// The city this Mac's time zone is named after. A first guess that needs no location access.
    static let local = named(after: .current, in: zoneTable) ?? renamed(.current).flatMap { named(after: $0, in: zoneTable) } ?? sanFrancisco

    /// Comes with every Mac: country, coordinates and time zone, separated by tabs.
    static let zoneTable = (try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) ?? ""

    /// The name in use today for a zone an older Mac was set to, such as America/Montreal, which is now America/Toronto.
    static func renamed(_ zone: TimeZone, in links: String = (try? String(contentsOfFile: "/usr/share/zoneinfo/tzdata.zi", encoding: .utf8)) ?? "") -> TimeZone? {
        // "L America/Toronto America/Montreal"
        for line in links.split(separator: "\n") where line.hasPrefix("L ") {
            let parts = line.split(separator: " ").map(String.init)
            if parts.count == 3, parts[2] == zone.identifier { return TimeZone(identifier: parts[1]) }
        }
        return nil
    }

    static func named(after zone: TimeZone, in table: String) -> Place? {
        // Compared by city, because Foundation still uses old names such as Asia/Calcutta.
        let city = ClockZones.displayCity(for: zone.identifier)
        for line in table.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t").map(String.init)
            guard fields.count > 2, ClockZones.displayCity(for: fields[2]) == city, let spot = coordinates(fields[1]) else { continue }
            let country = Locale(identifier: "en_US").localizedString(forRegionCode: fields[0]) ?? ""
            return Place(name: city, region: country, latitude: spot.latitude, longitude: spot.longitude)
        }
        return nil
    }

    /// "+2232+08822" or "+340308-1181434": degrees, minutes and sometimes seconds.
    private static func coordinates(_ text: String) -> (latitude: Double, longitude: Double)? {
        guard let split = text.dropFirst().firstIndex(where: { "+-".contains($0) }),
              let latitude = degrees(text[..<split], digits: 2), let longitude = degrees(text[split...], digits: 3) else { return nil }
        return (latitude, longitude)
    }

    private static func degrees(_ text: Substring, digits: Int) -> Double? {
        let number = text.dropFirst(), rest = number.dropFirst(digits)
        guard let whole = Double(number.prefix(digits)), let minutes = Double(rest.prefix(2)) else { return nil }
        let seconds = Double(rest.dropFirst(2)) ?? 0
        let value: Double = whole + minutes / 60 + seconds / 3600
        return text.hasPrefix("-") ? -value : value
    }
}
