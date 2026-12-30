import Foundation

/// What a file from Raycast's Export Snippets or Export Quicklinks would add. Reading it changes and opens nothing.
/// The format is described at manual.raycast.com/snippets and manual.raycast.com/quicklinks.
struct RaycastImport: Equatable, Identifiable {
    enum Failure: LocalizedError {
        case tooLarge, backup, wrongFormat

        var errorDescription: String? {
            switch self {
            case .tooLarge: "That file is too large to be a list of snippets or quicklinks."
            case .backup: "That is a full Raycast backup, which only Raycast can read. Run Export Snippets or Export Quicklinks there instead."
            case .wrongFormat: "That is not a file with Raycast snippets or quicklinks."
            }
        }
    }

    let id = UUID()
    private(set) var snippets: [Snippet] = []
    private(set) var links: [QuickLink] = []
    private(set) var foundSnippets = 0
    private(set) var foundLinks = 0
    /// Already in jpy, or twice in the file.
    private(set) var known = 0
    /// Names of links jpy has no way to open.
    private(set) var unusable: [String] = []
    /// Entries without a name or content.
    private(set) var empty = 0
    /// Snippets that lose a keyword another one has.
    private(set) var takenKeywords = 0
    /// Snippets with a placeholder that stays as plain text.
    private(set) var unfilled = 0

    static let maxSize = 10_000_000

    static func read(_ url: URL) throws -> Data {
        guard url.pathExtension.lowercased() != "rayconfig" else { throw Failure.backup }
        guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= maxSize else { throw Failure.tooLarge }
        return try Data(contentsOf: url)
    }

    init(_ data: Data, snippets existing: [Snippet], links existingLinks: [QuickLink]) throws {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data),
              entries.isEmpty || entries.contains(where: { $0.text != nil || $0.link != nil }) else { throw Failure.wrongFormat }
        var texts = Set(existing.map { [$0.name, $0.text] }), keywords = Set(existing.map { $0.keyword.lowercased() })
        var addresses = Set(existingLinks.map { [$0.name, $0.address] })
        for entry in entries {
            let name = entry.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let link = entry.link {
                foundLinks += 1
                guard !name.isEmpty, !link.isEmpty else { empty += 1; continue }
                guard let address = Self.address(link) else { unusable.append(name); continue }
                guard addresses.insert([name, address]).inserted else { known += 1; continue }
                links.append(QuickLink(name: name, address: address))
            } else {
                foundSnippets += 1
                guard !name.isEmpty, let text = entry.text.map(Self.text), !text.isEmpty else { empty += 1; continue }
                guard texts.insert([name, text]).inserted else { known += 1; continue }
                var keyword = entry.keyword?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !keyword.isEmpty, !keywords.insert(keyword.lowercased()).inserted {
                    keyword = ""
                    takenKeywords += 1
                }
                let filled = Set(Snippet.Placeholder.allCases.map(\.token))
                if text.matches(of: Self.placeholder).contains(where: { !filled.contains(String($0.output)) }) { unfilled += 1 }
                snippets.append(Snippet(name: name, keyword: keyword, text: text))
            }
        }
    }

    /// A field of another type counts as missing, so one odd entry does not spoil the file.
    private struct Entry: Decodable {
        var name, text, keyword, link: String?

        private enum Key: CodingKey { case name, text, keyword, link }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            name = try? values.decode(String.self, forKey: .name)
            text = try? values.decode(String.self, forKey: .text)
            keyword = try? values.decode(String.self, forKey: .keyword)
            link = try? values.decode(String.self, forKey: .link)
        }
    }

    /// Everything Raycast fills in, with or without options.
    private static var placeholder: Regex<Substring> {
        #/\{(?:argument|browser-tab|calculator|clipboard|date|datetime|day|selection|snippet|time|uuid)(?=[\s}|])[^{}]*\}/#
    }

    /// The cursor ends up behind the text anyway.
    private static func text(_ text: String) -> String {
        text.replacingOccurrences(of: "{datetime}", with: "{date} {time}").replacingOccurrences(of: "{cursor}", with: "")
    }

    /// One blank to fill in becomes the query. nil for several blanks, files, folders and anything else jpy does not open.
    private static func address(_ link: String) -> String? {
        let blanks = Set(link.matches(of: #/\{[^{}]*\}/#).map { String($0.output) })
        guard blanks.count <= 1 else { return nil }
        var address = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let blank = blanks.first {
            // Older exports use a name of their own, such as {Query}.
            guard blank.hasPrefix("{argument") || !blank.contains(placeholder) && blank.contains(#/^\{[\w ]+\}$/#) else { return nil }
            address = address.replacingOccurrences(of: blank, with: QuickLink.placeholder)
        }
        return QuickLink(name: "Link", address: address).isComplete ? address : nil
    }
}
