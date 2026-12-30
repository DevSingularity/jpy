import Foundation

enum NoteLoadResult: Equatable {
    case missing
    case loaded(String)
    case unreadable(String)
}

/// Where someone stopped writing.
struct NotePlace: Codable, Equatable {
    var note: Int
    var cursor: Int
}

/// The same in a folder somebody chose.
struct NoteFilePlace: Codable, Equatable {
    var path: String
    var cursor: Int
}

/// One plain text file per note. The first is `note.txt`, where the only note used to be.
struct NoteStore: Sendable {
    let directory: URL

    static var defaultDirectory: URL { .applicationSupportDirectory.appending(path: "jpy", directoryHint: .isDirectory) }

    private var extras: URL { directory.appending(path: "notes", directoryHint: .isDirectory) }
    private var placeURL: URL { extras.appending(path: "last.json") }
    private var filePlace: JSONFile<NoteFilePlace> { JSONFile(url: extras.appending(path: "last-file.json")) }
    /// Texts a chosen folder did not take, such as one on a drive that was pulled out.
    private var unsaved: JSONFile<[String]> { JSONFile(url: extras.appending(path: "unsaved.json")) }

    func owns(_ path: String) -> Bool { (path + "/").hasPrefix(directory.path + "/") }

    func url(for id: Int) -> URL {
        id == 1 ? directory.appending(path: "note.txt", directoryHint: .notDirectory)
            : extras.appending(path: "note-\(id).txt", directoryHint: .notDirectory)
    }

    /// Notes on disk, oldest first.
    func ids() -> [Int] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: extras.path)) ?? []
        let others = names.compactMap { $0.wholeMatch(of: #/note-(\d+)\.txt/#).flatMap { Int($0.1) } }.filter { $0 > 1 }
        return (FileManager.default.fileExists(atPath: url(for: 1).path) ? [1] : []) + others.sorted()
    }

    /// Follows a link, as reading and writing do.
    func file(_ id: Int) -> NoteFile? { NoteFile(url(for: id).resolvingSymlinksInPath()) }

    func load(_ id: Int) -> NoteLoadResult {
        let url = url(for: id)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return .missing }
        if isDirectory.boolValue { return .unreadable("\(url.lastPathComponent) is a folder, not a text file.") }
        do {
            guard let text = String(data: try Data(contentsOf: url), encoding: .utf8) else {
                return .unreadable("\(url.lastPathComponent) is not valid UTF-8 text.")
            }
            return .loaded(text)
        } catch {
            return .unreadable(error.localizedDescription)
        }
    }

    func save(_ text: String, id: Int) throws {
        let url = url(for: id)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    func delete(_ id: Int) throws {
        guard FileManager.default.fileExists(atPath: url(for: id).path) else { return }
        try FileManager.default.removeItem(at: url(for: id))
    }

    func place() -> NotePlace? {
        (try? Data(contentsOf: placeURL)).flatMap { try? JSONDecoder().decode(NotePlace.self, from: $0) }
    }

    /// Losing this only moves the cursor, so failures stay quiet.
    func savePlace(_ place: NotePlace) {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try? FileManager.default.createDirectory(at: extras, withIntermediateDirectories: true)
        try? JSONEncoder().encode(place).write(to: placeURL, options: .atomic)
    }

    func placeInFolder() -> NoteFilePlace? { filePlace.load() }
    func savePlace(_ place: NoteFilePlace) { try? filePlace.save(place) }

    func unsavedTexts() -> [String] { unsaved.load() ?? [] }

    /// An empty list takes the file away.
    func keepUnsaved(_ texts: [String]) {
        if texts.isEmpty { try? FileManager.default.removeItem(at: unsaved.url) } else { try? unsaved.save(texts) }
    }
}

enum NoteStats {
    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace)
            .filter { $0.contains { $0.isLetter || $0.isNumber } }
            .count
    }

    static func wordCountLabel(_ count: Int) -> String {
        count == 1 ? "1 word" : "\(count.formatted()) words"
    }

    static func label(_ text: String, counter: NotesOptions.Counter) -> String? {
        switch counter {
        case .words: wordCountLabel(wordCount(text))
        case .characters: text.count == 1 ? "1 character" : "\(text.count.formatted()) characters"
        case .nothing: nil
        }
    }
}
