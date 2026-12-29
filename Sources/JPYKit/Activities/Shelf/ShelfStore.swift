import Foundation

struct ShelfStore {
    let folder: URL

    static let standard = ShelfStore(folder: .applicationSupportDirectory.appending(path: "jpy"))

    private var file: URL { folder.appending(path: "shelf.json") }

    func load() -> [ShelfItem] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        if let items = try? JSONDecoder().decode([ShelfItem].self, from: data) { return items }
        // Set an unreadable file aside so the next save does not destroy it.
        try? FileManager.default.moveItem(at: file, to: folder.appending(path: Self.asidePrefix + "\(UUID().uuidString).json"))
        return []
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
