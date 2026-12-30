import Foundation

/// An address or a folder opened from Search, with what was typed after its keyword.
struct QuickLink: Codable, Identifiable, Equatable {
    static let placeholder = "{query}"

    var id = UUID()
    var name = ""
    var keyword = ""
    var address = ""
    /// The name of the app to open it with, because its place differs between Macs. nil is the usual one.
    var app: String?

    /// Fixed identifiers, so habits survive until someone changes the list.
    static let standard = [
        QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000001")!, name: "Google", keyword: "g", address: "https://www.google.com/search?q={query}"),
        QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000002")!, name: "YouTube", keyword: "yt", address: "https://www.youtube.com/results?search_query={query}"),
        QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000003")!, name: "Wikipedia", keyword: "w", address: "https://en.wikipedia.org/w/index.php?search={query}"),
        QuickLink(id: UUID(uuidString: "6A707900-0000-4000-8000-000000000004")!, name: "GitHub", keyword: "gh", address: "https://github.com/search?q={query}"),
    ]

    private var template: Template { Template(address.trimmingCharacters(in: .whitespaces), for: isFile ? .path : .link) }

    var blanks: [Blank] { address.contains("{") ? template.blanks : [] }
    var takesQuery: Bool { !blanks.isEmpty }
    /// Can end every search: a website that needs nothing but the words.
    var isSearch: Bool { !isFile && !opensApp && !blanks.isEmpty && blanks.dropFirst().allSatisfy { $0.usual != nil } && !sendsCopy }
    /// Puts what was copied into an address that leaves this Mac or goes to another app.
    var sendsCopy: Bool { !isFile && address.contains("{clipboard") && template.usesClipboard }
    /// Without words these open the site itself, so nothing has to be asked first.
    var isOnlyQuery: Bool { blanks.map(\.id) == ["query"] && address.contains(Self.placeholder) }

    var isFile: Bool { ["/", "~/"].contains { address.trimmingCharacters(in: .whitespaces).hasPrefix($0) } }
    var isComplete: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && url(for: "a") != nil }

    /// True for a valid address that is not a website, such as shortcuts://.
    var opensApp: Bool { !isFile && url(for: "a").map { !["http", "https"].contains($0.scheme?.lowercased()) } ?? false }

    /// The same words in every blank. Without any, a search address opens the site itself.
    func url(for query: String) -> URL? {
        let url = url(Dictionary(blanks.map { ($0.id, query) }) { first, _ in first }, from: .init())
        guard query.isEmpty, isOnlyQuery, !isFile, !opensApp, let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        (parts.path, parts.query, parts.fragment) = ("/", nil, nil)
        return parts.url
    }

    /// Whatever fills the blanks can never change the rest of the address.
    func url(_ values: [String: String], from source: Template.Source) -> URL? {
        let text = template.filled(values, from: source).text
        if isFile { return URL(fileURLWithPath: (text as NSString).expandingTildeInPath) }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), !["file", "javascript", "data"].contains(scheme) else { return nil }
        return ["http", "https"].contains(scheme) && url.host()?.isEmpty ?? true ? nil : url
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
