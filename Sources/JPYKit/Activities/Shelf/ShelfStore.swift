import Foundation

struct ShelfStore {
    let folder: URL

    static let standard = ShelfStore(folder: .applicationSupportDirectory.appending(path: "jpy"))

    private var file: URL { folder.appending(path: "shelf.json") }

    func load() -> [ShelfItem] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        if let items = try? JSONDecoder().decode([ShelfItem].self, from: data) { return items }
        // Set an unreadable file aside so the next save does not destroy it.
        try? FileManager.default.moveItem(at: file, to: folder.appending(path: "shelf-unreadable-\(UUID().uuidString).json"))
        return []
    }

    func save(_ items: [ShelfItem]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: file, options: .atomic)
    }
}
