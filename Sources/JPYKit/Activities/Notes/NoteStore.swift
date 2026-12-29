import Foundation

enum NoteLoadResult: Equatable {
    case missing
    case loaded(String)
    case unreadable(String)
}

struct NoteStore: Sendable {
    static let fileName = "note.txt"

    let directory: URL

    static var defaultDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        return support.appending(path: "jpy", directoryHint: .isDirectory)
    }

    var fileURL: URL {
        directory.appending(path: Self.fileName, directoryHint: .notDirectory)
    }

    func load() -> NoteLoadResult {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory) else {
            return .missing
        }
        if isDirectory.boolValue {
            return .unreadable("note.txt is a folder, not a text file.")
        }
        do {
            let data = try Data(contentsOf: fileURL)
            guard let text = String(data: data, encoding: .utf8) else {
                return .unreadable("note.txt is not valid UTF-8 text.")
            }
            return .loaded(text)
        } catch {
            return .unreadable(error.localizedDescription)
        }
    }

    func save(_ text: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: fileURL, options: .atomic)
    }
}

enum NoteStats {
    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace)
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
            .count
    }

    static func wordCountLabel(_ count: Int) -> String {
        count == 1 ? "1 word" : "\(count) words"
    }
}
