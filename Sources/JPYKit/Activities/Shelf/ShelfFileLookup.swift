import Foundation

extension ShelfFile {
    /// nil when the file is not there.
    init?(url: URL) {
        guard let bookmark = try? url.bookmarkData() else { return nil }
        self.init(bookmark: bookmark, path: url.path)
    }

    /// Follows the file if it moved. nil means it is gone, in the Trash, or on a disk that is not connected.
    func located() -> ShelfFile? {
        var isStale = false
        let resolved = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                relativeTo: nil, bookmarkDataIsStale: &isStale)
        guard let found = [resolved, url].compactMap({ $0 }).first(where: Self.isUsable) else { return nil }
        if found == resolved, !isStale { return ShelfFile(bookmark: bookmark, path: found.path) }
        return ShelfFile(url: found)
    }

    private static func isUsable(_ url: URL) -> Bool {
        let isTrashed = url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
        return !isTrashed && FileManager.default.fileExists(atPath: url.path)
    }
}
