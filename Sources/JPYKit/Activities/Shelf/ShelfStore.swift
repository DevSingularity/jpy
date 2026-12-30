import Foundation

struct ShelfStore {
    let folder: URL

    static let standard = ShelfStore(folder: .applicationSupportDirectory.appending(path: "jpy"))

    private var file: URL { folder.appending(path: "shelf.json") }

    func load() -> [ShelfItem] {
        do {
            let read = try JSONDecoder().decode([Readable].self, from: Data(contentsOf: file)), items = read.compactMap(\.item).map(atHome)
            if items.count < read.count {
                // A later jpy knows more kinds of items. The rest goes on without them, and the whole list stays beside it.
                try FileManager.default.copyItem(at: file, to: aside)
                try? save(items)
            }
            return items
        } catch CocoaError.fileReadNoSuchFile { return [] } catch {}
        // Set an unreadable file aside so the next save does not destroy it.
        try? FileManager.default.moveItem(at: file, to: aside)
        return []
    }

    private struct Readable: Decodable {
        let item: ShelfItem?
        init(from decoder: any Decoder) { item = try? ShelfItem(from: decoder) }
    }

    /// The folder may have come from another Mac, where the home folder had another name.
    private func atHome(_ item: ShelfItem) -> ShelfItem {
        guard var file = item.file, let path = received.current(file.path) else { return item }
        file.path = path
        return ShelfItem(id: item.id, content: .file(file), added: item.added)
    }

    private var aside: URL { folder.appending(path: "shelf-unreadable-\(UUID().uuidString).json") }

    var received: ShelfFolder { ShelfFolder(url: folder.appending(path: "shelf-files")) }

    func save(_ items: [ShelfItem]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: file, options: .atomic)
    }
}
