import Foundation

/// One Codable value on disk. An unreadable file is set aside, never overwritten.
struct JSONFile<Value: Codable> {
    let url: URL

    func load() -> Value? {
        do {
            return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile { return nil } catch {}
        let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(UUID().uuidString).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }

    func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
