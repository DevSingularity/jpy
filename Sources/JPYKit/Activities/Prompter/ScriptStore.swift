import Foundation

struct ScriptStore: Sendable {
    enum Failure: LocalizedError, Equatable {
        case notText
        var errorDescription: String? { "script.txt is not plain text." }
    }

    let directory: URL
    var fileURL: URL { directory.appending(path: "script.txt", directoryHint: .notDirectory) }

    /// nil when there is no file yet. Throws when one exists but cannot be read, so it is never overwritten.
    func load() throws -> String? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        guard let text = String(data: try Data(contentsOf: fileURL), encoding: .utf8) else { throw Failure.notText }
        return text
    }

    func save(_ text: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: fileURL, options: .atomic)
    }
}
