import AppKit

/// Turns whatever was dropped into shelf items.
enum ShelfPasteboard {
    private static let urlName = NSPasteboard.PasteboardType("public.url-name")

    static func items(on pasteboard: NSPasteboard) -> [ShelfItem] {
        (pasteboard.pasteboardItems ?? []).compactMap { content(of: $0).map { ShelfItem(content: $0) } }
    }

    private static func content(of item: NSPasteboardItem) -> ShelfItem.Content? {
        if let string = item.string(forType: .fileURL) {
            // Finder can hand over file reference URLs, which carry an id instead of a path.
            guard let url = NSURL(string: string)?.filePathURL else { return nil }
            return ShelfFile(url: url).map(ShelfItem.Content.file)
        }
        let text = item.string(forType: .string)
        if let url = item.string(forType: .URL).flatMap(webURL) ?? text.flatMap(webURL) {
            let title = (item.string(forType: urlName) ?? text)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let isUseful = title.map { !$0.isEmpty && webURL($0) == nil } ?? false
            return .link(ShelfLink(url: url, title: isUseful ? title : nil))
        }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return .text(text)
    }

    /// Only a string that is nothing but a web address counts as a link.
    static func webURL(_ string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed),
              ["http", "https"].contains(url.scheme?.lowercased()),
              url.host()?.isEmpty == false
        else { return nil }
        return url
    }
}
