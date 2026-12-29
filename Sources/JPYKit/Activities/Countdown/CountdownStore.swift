import Foundation

/// One readable file, written whole or not at all.
struct CountdownStore: Sendable {
    enum Loaded: Equatable {
        case items([CountdownItem])
        case unreadable(String)
    }

    let url: URL

    init(directory: URL = NoteStore.defaultDirectory) {
        url = directory.appending(path: "countdowns.json", directoryHint: .notDirectory)
    }

    func load() -> Loaded {
        guard FileManager.default.fileExists(atPath: url.path) else { return .items([]) }
        do {
            return .items(try JSONDecoder().decode([CountdownItem].self, from: Data(contentsOf: url)))
        } catch is DecodingError {
            return .unreadable("\(url.lastPathComponent) is damaged. It was left as it is.")
        } catch {
            return .unreadable(error.localizedDescription)
        }
    }

    func save(_ items: [CountdownItem]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(items).write(to: url, options: .atomic)
    }
}
