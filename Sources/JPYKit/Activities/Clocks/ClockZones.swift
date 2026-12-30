import Foundation

struct ClockZoneOption: Equatable, Identifiable {
    let identifier: String
    let city: String
    let region: String
    fileprivate let cityKey: String
    fileprivate let codes: [String]
    fileprivate let searchText: String

    var id: String { place.id }
    var place: ClockPlace { ClockPlace(zone: identifier, city: city) }

    init(identifier: String, city: String, region: String, codes: [String] = []) {
        self.identifier = identifier
        self.city = city
        self.region = region
        self.codes = codes
        cityKey = city.searchKey
        searchText = ([city, region, identifier.replacingOccurrences(of: "_", with: " ")] + codes).joined(separator: " ").searchKey
    }
}

enum ClockZones {
    private static let cityOverrides = [
        "Asia/Calcutta": "Kolkata", "Asia/Katmandu": "Kathmandu", "Asia/Saigon": "Ho Chi Minh City", "Asia/Rangoon": "Yangon", "Europe/Kiev": "Kyiv",
    ]

    private static let popular = [
        "San Francisco", "New York", "London", "Berlin", "Mumbai", "Tokyo", "Singapore", "Sydney", "Dubai", "Paris", "Toronto", "Los Angeles",
        "Delhi", "Chicago", "Hong Kong", "Amsterdam", "São Paulo", "Seoul",
    ]

    private static let catalog: [ClockZoneOption] = {
        let cities = CityGroup.all.filter { TimeZone(identifier: $0.zone) != nil }.flatMap { group in
            group.cities.map { ClockZoneOption(identifier: group.zone, city: $0, region: group.country, codes: group.codes) }
        }
        let named = Set(cities.map(\.cityKey))
        let rest = TimeZone.knownTimeZoneIdentifiers
            .map { ClockZoneOption(identifier: $0, city: displayCity(for: $0), region: displayRegion(for: $0)) }
            .filter { !named.contains($0.cityKey) }
        return cities + rest.sorted { $0.city.localizedCaseInsensitiveCompare($1.city) == .orderedAscending }
    }()

    static func displayCity(for identifier: String) -> String {
        cityOverrides[identifier] ?? (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ")
    }

    private static func displayRegion(for identifier: String) -> String {
        let parts = identifier.split(separator: "/")
        return parts.count > 1 ? parts.dropLast().joined(separator: ", ").replacingOccurrences(of: "_", with: " ") : "Time zone"
    }

    /// Best match first: the whole name, code or country, the start of a name, the start of a word, then anything else.
    static func search(_ query: String, excluding: Set<String>, limit: Int = 6) -> [ClockZoneOption] {
        let key = query.searchKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let open = catalog.filter { !excluding.contains($0.id) }
        guard !key.isEmpty else {
            return Array(popular.compactMap { name in open.first { $0.city == name } }.prefix(limit))
        }
        let terms = key.split(whereSeparator: \.isWhitespace)
        let ranked = open.compactMap { option -> (rank: Int, option: ClockZoneOption)? in
            guard terms.allSatisfy({ option.searchText.contains($0) }) else { return nil }
            if option.cityKey == key || option.codes.contains(key) || option.region.searchKey == key { return (0, option) }
            if option.cityKey.hasPrefix(key) { return (1, option) }
            if option.cityKey.contains(" \(key)") { return (2, option) }
            if option.searchText.hasPrefix(key) || option.searchText.contains(" \(key)") { return (3, option) }
            return (4, option)
        }
        return (0...4).flatMap { rank in ranked.filter { $0.rank == rank }.map(\.option) }.prefix(limit).map { $0 }
    }
}

private extension String {
    var searchKey: String { folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")) }
}
