import Foundation

struct Note: Identifiable, Equatable {
    enum LoadState: Equatable {
        case notLoaded, loaded
        /// The words are on their way from the cloud.
        case inCloud
        case unreadable(String)
        /// Will never be a note, such as a picture named .txt.
        case refused(String)
    }

    let id: Int
    /// The name of its file, in a folder somebody chose. nil while it follows the first line, and always in jpy's own folder.
    /// Before there is a file it can lead into a folder inside: Daily/2026-12-31.
    var name: String?
    var text = ""
    /// What the file holds. nil when there is no file yet.
    var saved: String?
    var state = LoadState.notLoaded
    /// As it was when it was read. nil when there is none yet.
    var file: NoteFile?

    /// What belongs in the file: in one with Windows line endings, new lines get them too.
    var fileText: String {
        guard let saved, Self.isWindows(saved) else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n", options: .literal).replacingOccurrences(of: "\n", with: "\r\n", options: .literal)
    }

    var needsSaving: Bool { state == .loaded && fileText != saved ?? "" }

    private static func isWindows(_ text: String) -> Bool {
        var previous: UInt8 = 0, isFound = false
        for byte in text.utf8 {
            if byte == 10 {
                guard previous == 13 else { return false }
                isFound = true
            }
            previous = byte
        }
        return isFound
    }

    var title: String { name.map { NoteName.visible($0.split(separator: "/").last.map(String.init) ?? $0) } ?? firstLine ?? "Empty note" }

    /// The first line with words, without list marks.
    var firstLine: String? {
        text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingPrefix(#/\s*(- \[[ xX]\]|[-*#]+)?\s*/#).prefix(80) }
            .first { !$0.isEmpty }.map(String.init)
    }

    /// Safe to use as a file name.
    var fileName: String {
        let name = title.map { "/:\\".contains($0) ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ".")))
        return (name.isEmpty ? "Note" : String(name.prefix(60))) + ".txt"
    }
}
