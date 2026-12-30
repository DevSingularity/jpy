import AppKit

struct ShelfFile: Codable, Equatable {
    var bookmark: Data
    /// Last known location, used for the name and when the bookmark cannot be resolved.
    var path: String

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { FileManager.default.displayName(atPath: path) }
}

struct ShelfLink: Codable, Equatable {
    var url: URL
    var title: String?

    var host: String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

struct ShelfItem: Codable, Equatable, Identifiable {
    enum Content: Codable, Equatable {
        case file(ShelfFile)
        case link(ShelfLink)
        case text(String)
    }

    var id = UUID()
    var content: Content
    /// When it arrived. nil on shelves saved before this was noted.
    var added: Date?
    /// Set when it came here by itself as a finished download. Only the last few stay.
    var isDownload: Bool?

    var file: ShelfFile? {
        if case .file(let file) = content { file } else { nil }
    }

    var name: String {
        switch content {
        case .file(let file): file.name
        case .link(let link): link.host
        case .text: "Text"
        }
    }

    /// Two items with the same key are the same thing.
    var key: String {
        switch content {
        case .file(let file): "file:" + file.url.resolvingSymlinksInPath().path
        case .link(let link): "link:" + link.url.absoluteString
        case .text(let text): "text:" + text
        }
    }

    /// What other apps receive from a drag, a copy or a share.
    var payload: any NSPasteboardWriting {
        switch content {
        case .file(let file): file.url as NSURL
        case .link(let link): link.url as NSURL
        case .text(let text): text as NSString
        }
    }

    /// The address a double-click opens. Text has none.
    var url: URL? {
        switch content {
        case .file(let file): file.url
        case .link(let link): link.url
        case .text: nil
        }
    }
}

extension [ShelfItem] {
    /// Puts new items first. Something already on the shelf moves up and keeps its identity.
    func adding(_ new: [ShelfItem]) -> [ShelfItem] {
        let known = Dictionary(map { ($0.key, $0.id) }, uniquingKeysWith: { first, _ in first })
        let front = new.map { item in
            var item = item
            item.id = known[item.key] ?? item.id
            return item
        }
        return (front + self).withoutDuplicates()
    }

    /// Downloads that make room for newer ones.
    var olderDownloads: Set<UUID> { Set(filter { $0.isDownload == true }.dropFirst(Downloads.kept).map(\.id)) }

    /// Items that have been here longer than `days`. 0 means they may stay.
    func expired(afterDays days: Int, now: Date) -> Set<UUID> {
        guard days > 0 else { return [] }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return Set(filter { ($0.added ?? now) < cutoff }.map(\.id))
    }

    func withoutDuplicates() -> [ShelfItem] {
        var seen = Set<String>()
        return filter { seen.insert($0.key).inserted }
    }
}
