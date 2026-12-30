import Foundation

struct Note: Identifiable, Equatable {
    enum LoadState: Equatable {
        case notLoaded, loaded
        case unreadable(String)
    }

    let id: Int
    var text = ""
    /// What the file holds. nil when there is no file yet.
    var saved: String?
    var state = LoadState.notLoaded

    var needsSaving: Bool { state == .loaded && text != saved ?? "" }

    /// The first line with words, without list marks.
    var title: String {
        let line = text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingPrefix(#/\s*(- \[[ xX]\]|[-*#]+)?\s*/#).prefix(80) }
            .first { !$0.isEmpty }
        return line.map(String.init) ?? "Empty note"
    }

    /// Safe to use as a file name.
    var fileName: String {
        let name = title.map { "/:\\".contains($0) ? "-" : String($0) }.joined().trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ".")))
        return (name.isEmpty ? "Note" : String(name.prefix(60))) + ".txt"
    }
}
