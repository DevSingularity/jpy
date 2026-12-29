import Foundation

struct ClockZoneOption: Equatable, Identifiable {
    let identifier: String
    let city: String
    let region: String
    let searchText: String
    let aliasText: String

    var id: String { identifier }
}

enum ClockZones {
    private static let aliases: [String: [String]] = [
        "America/Los_Angeles": ["san francisco", "sf", "seattle", "san jose", "portland", "las vegas", "california", "pdt", "pst"],
        "America/New_York": ["nyc", "boston", "miami", "washington", "atlanta", "philadelphia", "edt", "est"],
        "America/Chicago": ["austin", "dallas", "houston", "minneapolis", "cdt", "cst"],
        "America/Denver": ["boulder", "salt lake", "mdt", "mst"],
        "Europe/London": ["uk", "britain", "england", "manchester", "edinburgh", "bst", "gmt"],
        "Europe/Paris": ["france", "lyon", "cest", "cet"],
        "Europe/Berlin": ["germany", "munich", "hamburg", "frankfurt"],
        "Europe/Madrid": ["spain", "barcelona"],
        "Europe/Rome": ["italy", "milan"],
        "Europe/Zurich": ["switzerland", "geneva"],
        "Europe/Amsterdam": ["netherlands", "holland"],
        "Asia/Kolkata": ["india", "kolkata", "mumbai", "delhi", "bangalore", "bengaluru", "chennai", "hyderabad", "calcutta", "ist"],
        "Asia/Calcutta": ["india", "kolkata", "mumbai", "delhi", "bangalore", "bengaluru", "chennai", "hyderabad", "calcutta", "ist"],
        "Asia/Shanghai": ["china", "beijing", "shenzhen", "hangzhou"],
        "Asia/Tokyo": ["japan", "osaka", "kyoto", "jst"],
        "Asia/Seoul": ["korea", "south korea", "kst"],
        "Asia/Singapore": ["sg", "sgt"],
        "Asia/Dubai": ["uae", "abu dhabi"],
        "Australia/Sydney": ["nsw", "aest", "aedt"],
        "Pacific/Auckland": ["new zealand", "nz"],
    ]

    private static let displayCityOverrides: [String: String] = [
        "Asia/Calcutta": "Kolkata",
        "Asia/Saigon": "Ho Chi Minh City",
        "Europe/Kiev": "Kyiv",
    ]

    private static let popularOrder = [
        "America/Los_Angeles",
        "America/New_York",
        "Europe/London",
        "Europe/Paris",
        "Europe/Berlin",
        "Asia/Dubai",
        "Asia/Calcutta",
        "Asia/Kolkata",
        "Asia/Singapore",
        "Asia/Tokyo",
        "Australia/Sydney",
        "America/Chicago",
        "America/Toronto",
    ]

    private static let catalog: [ClockZoneOption] = {
        TimeZone.knownTimeZoneIdentifiers
            .filter { !$0.hasPrefix("Etc/") }
            .map { identifier in
                let city = displayCity(for: identifier)
                let region = displayRegion(for: identifier)
                let extraAliases = aliases[identifier] ?? []
                let aliasJoined = extraAliases.joined(separator: " ")
                let searchable = [city, region, identifier.replacingOccurrences(of: "_", with: " "), aliasJoined]
                    .joined(separator: " ")
                    .lowercased()
                return ClockZoneOption(
                    identifier: identifier,
                    city: city,
                    region: region,
                    searchText: searchable,
                    aliasText: aliasJoined
                )
            }
            .sorted { $0.city.localizedCaseInsensitiveCompare($1.city) == .orderedAscending }
    }()

    private static let byID: [String: ClockZoneOption] = {
        Dictionary(uniqueKeysWithValues: catalog.map { ($0.identifier, $0) })
    }()

    static func displayCity(for identifier: String) -> String {
        if let override = displayCityOverrides[identifier] { return override }
        let parts = identifier.split(separator: "/")
        let raw = parts.last.map(String.init) ?? identifier
        return raw.replacingOccurrences(of: "_", with: " ")
    }

    static func displayRegion(for identifier: String) -> String {
        let parts = identifier.split(separator: "/")
        guard parts.count > 1 else { return "UTC" }
        return parts.dropLast().joined(separator: " / ").replacingOccurrences(of: "_", with: " ")
    }

    static func search(_ query: String, excluding: Set<String>, limit: Int = 6) -> [ClockZoneOption] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty {
            let popular = popularOrder
                .filter { !excluding.contains($0) }
                .compactMap { byID[$0] }
            if popular.count >= limit { return Array(popular.prefix(limit)) }
            let rest = catalog.filter { !excluding.contains($0.identifier) && !popularOrder.contains($0.identifier) }
            return Array((popular + rest).prefix(limit))
        }

        let terms = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        var cityPrefix: [ClockZoneOption] = []
        var aliasMatch: [ClockZoneOption] = []
        var otherMatch: [ClockZoneOption] = []

        for option in catalog where !excluding.contains(option.identifier) {
            guard terms.allSatisfy({ option.searchText.contains($0) }) else { continue }
            let cityLower = option.city.lowercased()
            if cityLower.hasPrefix(trimmed) {
                cityPrefix.append(option)
            } else if !option.aliasText.isEmpty && option.aliasText.contains(trimmed) {
                aliasMatch.append(option)
            } else {
                otherMatch.append(option)
            }
        }

        return Array((cityPrefix + aliasMatch + otherMatch).prefix(limit))
    }
}
