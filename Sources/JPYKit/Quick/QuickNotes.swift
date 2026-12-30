import Foundation

/// The notes Search finds by their words. Nothing is read before somebody types, and nothing is kept once Search closes.
@MainActor
final class QuickNotes {
    /// Until it is set, Search leaves notes out.
    var load: (() async -> [NoteSearch.Page])?
    var open: (NoteHit) -> Void = { _ in }
    private var pages: Task<[NoteSearch.Page], Never>?
    private var search: Task<Void, Never>?
    private var found: (words: [String], hits: [NoteHit]) = ([], [])

    /// True while something may still be found.
    var isLooking: Bool { search != nil }

    /// `onFound` is called once the hits are there. nil words leave none.
    func find(_ words: [String]?, onFound: @escaping () -> Void) {
        search?.cancel()
        guard let words, let load else { return (search, found) = (nil, ([], [])) }
        search = Task {
            // Every letter on the way is not a word to look for.
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            let reading = pages ?? Task { await load() }
            pages = reading
            let all = await reading.value
            let hits = await Task.detached(priority: .userInitiated) { NoteSearch.hits(for: words, in: all) }.value
            guard !Task.isCancelled else { return }
            (search, found) = (nil, (words, hits))
            onFound()
        }
    }

    /// Hits of the letters before stay while they still fit, so the list does not flicker.
    func hits(for query: String) -> [NoteHit] {
        guard let words = NoteSearch.words(query) else { return [] }
        if words == found.words { return found.hits }
        return found.hits.filter { hit in
            let text = ClipboardRanking.fold("\(hit.title) \(hit.line)")
            return words.allSatisfy { ClipboardRanking.quality(of: ClipboardRanking.fold($0), in: text) > 1 }
        }
    }

    func close() {
        search?.cancel()
        pages?.cancel()
        (search, pages, found) = (nil, nil, ([], []))
    }

    func loadDemo(_ words: [String]?) {
        let pages = Note.demo.map { NoteSearch.Page(url: URL(fileURLWithPath: "/note-\($0.id).txt"), title: $0.title, text: $0.text) }
        found = words.map { ($0, NoteSearch.hits(for: $0, in: pages)) } ?? ([], [])
    }
}
