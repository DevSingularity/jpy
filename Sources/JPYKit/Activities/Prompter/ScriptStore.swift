import Foundation

struct ScriptStore: Sendable {
    enum Failure: LocalizedError, Equatable {
        case notText, damaged
        var errorDescription: String? {
            switch self {
            case .notText: "script.txt is not plain text."
            case .damaged: "scripts.json is damaged."
            }
        }
    }

    let directory: URL
    var fileURL: URL { directory.appending(path: "scripts.json", directoryHint: .notDirectory) }
    /// The single script of earlier versions. It is read once and never changed.
    var oldFileURL: URL { directory.appending(path: "script.txt", directoryHint: .notDirectory) }

    /// nil when there is nothing yet. Throws when a file exists but cannot be read, so it is never overwritten.
    func load() throws -> ScriptLibrary? {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let data = try Data(contentsOf: fileURL)
            guard let library = try? JSONDecoder().decode(ScriptLibrary.self, from: data) else { throw Failure.damaged }
            return library
        }
        guard FileManager.default.fileExists(atPath: oldFileURL.path) else { return nil }
        guard let text = String(data: try Data(contentsOf: oldFileURL), encoding: .utf8) else { throw Failure.notText }
        return ScriptLibrary(PrompterScript(text: text))
    }

    func save(_ library: ScriptLibrary) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        try encoder.encode(library).write(to: fileURL, options: .atomic)
    }
}
