import Foundation

/// An address opened from Search, with what was typed after its keyword.
struct QuickLink: Codable, Identifiable, Equatable {
    static let placeholder = "{query}"

    var id = UUID()
    var name = ""
    var keyword = ""
    var address = ""

    /// Fixed identifiers, so habits survive until someone changes the list.
    static let standard = [
        QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000001")!, name: "Google", keyword: "g", address: "https://www.google.com/search?q={query}"),
        QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000002")!, name: "YouTube", keyword: "yt", address: "https://www.youtube.com/results?search_query={query}"),
        QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000003")!, name: "Wikipedia", keyword: "w", address: "https://en.wikipedia.org/w/index.php?search={query}"),
        QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000004")!, name: "GitHub", keyword: "gh", address: "https://github.com/search?q={query}"),
    ]

    var takesQuery: Bool { address.contains(Self.placeholder) }
    var isComplete: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && url(for: "a") != nil }

    /// True for a valid address that is not a website, such as shortcuts://.
    var opensApp: Bool { url(for: "a").map { !["http", "https"].contains($0.scheme?.lowercased()) } ?? false }

    /// Without a query, a search address opens the site itself.
    func url(for query: String) -> URL? {
        let text = address.trimmingCharacters(in: .whitespaces)
        // Only plain characters stay, so a query can never change the rest of the address.
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: safe),
              let url = URL(string: text.replacingOccurrences(of: Self.placeholder, with: encoded)),
              let scheme = url.scheme?.lowercased(), !["file", "javascript", "data"].contains(scheme) else { return nil }
        let isWeb = ["http", "https"].contains(scheme)
        if isWeb, url.host()?.isEmpty ?? true { return nil }
        guard takesQuery, query.isEmpty, isWeb, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        (parts.path, parts.query, parts.fragment) = ("/", nil, nil)
        return parts.url
    }

    /// The words after the keyword or name: "g swift actors" gives "swift actors". nil when it starts with neither.
    func query(in text: String) -> String? {
        for lead in [keyword, name] where !lead.isEmpty {
            if text.count > lead.count + 1, text.lowercased().hasPrefix(lead.lowercased() + " ") {
                return String(text.dropFirst(lead.count + 1)).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
