import Foundation

struct ShelfStore {
    let folder: URL

    static let standard = ShelfStore(folder: .applicationSupportDirectory.appending(path: "jpy"))

    private var file: URL { folder.appending(path: "shelf.json") }

    func load() -> [ShelfItem] {
        do {
            return try JSONDecoder().decode([ShelfItem].self, from: Data(contentsOf: file)).map(atHome)
        } catch CocoaError.fileReadNoSuchFile { return [] } catch {}
        // Set an unreadable file aside so the next save does not destroy it.
        try? FileManager.default.moveItem(at: file, to: folder.appending(path: Self.asidePrefix + "\(UUID().uuidString).json"))
        return []
    }

    /// The folder may have come from another Mac, where the home folder had another name.
    private func atHome(_ item: ShelfItem) -> ShelfItem {
        guard var file = item.file, let path = received.current(file.path) else { return item }
        file.path = path
        return ShelfItem(id: item.id, content: .file(file), added: item.added)
    }

    private static let asidePrefix = "shelf-unreadable-"

    /// A list that cannot be read may still name files in jpy's own folder, so none of those may be cleared.
    var mayReferToMore: Bool {
        FileManager.default.fileExists(atPath: file.path) && (try? Data(contentsOf: file)) == nil
            || ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains { $0.hasPrefix(Self.asidePrefix) }
    }

    var received: ShelfFolder { ShelfFolder(url: folder.appending(path: "shelf-files")) }

    func save(_ items: [ShelfItem]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: file, options: .atomic)
    }
}
