import Foundation

/// A note with the words Search looked for.
struct NoteHit: Equatable, Sendable {
    let url: URL
    let title: String
    /// The line with the words. Empty when they are in the title.
    let line: String
    /// What stands around them.
    let excerpt: String
    /// Where they are, in UTF-16 units.
    let place: Int
}

/// Looks for words in notes. The files are read once for each visit to Search, and forgotten after it.
enum NoteSearch {
    static let fileLimit = 2000
    private static let sizeLimit = 20_000_000

    struct Page: Sendable {
        let url: URL, title: String, text: String
        /// Lower case without accents.
        let titleBytes: [UInt8], bytes: [UInt8]

        init(url: URL, title: String, text: String) {
            (self.url, self.title, self.text) = (url, title, text)
            (titleBytes, bytes) = (ClipboardRanking.fold(title), ClipboardRanking.fold(text))
        }
    }

    /// The last changed first. What is still in the cloud is found by its name only.
    static func pages(in folder: NoteFolder) -> [Page] {
        var size = 0
        return ((try? folder.list(limit: fileLimit)) ?? []).map { file in
            var text = ""
            if size < sizeLimit, case .text(let words, _) = NoteFolder.read(file.url) { text = words }
            size += text.utf8.count
            return Page(url: file.url, title: NoteName.visible(file.name), text: text)
        }
    }

    static func pages(in store: NoteStore) -> [Page] {
        store.ids().reversed().compactMap { id in
            guard case .loaded(let text) = store.load(id), !text.isEmpty else { return nil }
            return Page(url: store.url(for: id), title: Note(id: id, text: text).title, text: text)
        }
    }

    /// nil when there is too little to look for.
    static func words(_ query: String) -> [String]? {
        let words = query.prefix(200).split(separator: " ").map(String.init)
        guard words.contains(where: { $0.count > 2 || $0.count > 1 && isUnspaced($0) }), Emoji.query(in: query) == nil, !Calculator.isSum(query) else { return nil }
        return words
    }

    /// Those with the words in the title first, the newest first among equals.
    static func hits(for words: [String], in pages: [Page], limit: Int = 4) -> [NoteHit] {
        let wanted = words.map { (bytes: ClipboardRanking.fold($0), least: isUnspaced($0) ? 0 : 1) }
        func has(_ word: (bytes: [UInt8], least: Int), _ text: [UInt8]) -> Bool { ClipboardRanking.quality(of: word.bytes, in: text) > word.least }
        var titles: [Page] = [], texts: [Page] = []
        for page in pages where titles.count < limit {
            if wanted.allSatisfy({ has($0, page.titleBytes) }) { titles.append(page) } else if texts.count < limit, wanted.allSatisfy({ has($0, page.titleBytes) || has($0, page.bytes) }) { texts.append(page) }
        }
        let longest = words.max { $0.count < $1.count } ?? ""
        return (titles.map { hit($0, longest, isTitle: true) } + texts.map { hit($0, longest, isTitle: false) }).prefix(limit).map { $0 }
    }

    /// Chinese, Japanese, Thai and others write no space between words, so a word can start anywhere.
    private static func isUnspaced(_ word: String) -> Bool { word.unicodeScalars.contains { $0.value >= 0xE00 } }

    private static func hit(_ page: Page, _ word: String, isTitle: Bool) -> NoteHit {
        let text = page.text as NSString, found = range(of: word, in: text)
        let line = text.lineRange(for: NSRange(location: found.location, length: 0))
        // A paragraph can be a page long. Start a little before the word then.
        let start = found.location - line.location > 40 ? found.location - 24 : line.location
        let shown = clean(text, NSRange(location: start, length: min(NSMaxRange(line) - start, 140)))
            .trimmingPrefix(#/\s*(- \[[ xX]\]|[-*#]+)?\s*/#).trimmingCharacters(in: .whitespacesAndNewlines)
        let around = max(0, line.location - 160)
        return NoteHit(url: page.url, title: page.title, line: isTitle ? "" : (start > line.location ? "…" : "") + shown,
                       excerpt: clean(text, NSRange(location: around, length: min(text.length - around, 900))).trimmingCharacters(in: .whitespacesAndNewlines), place: found.location)
    }

    /// The first place where a word starts like this.
    private static func range(of word: String, in text: NSString) -> NSRange {
        var from = 0, first: NSRange?
        for _ in 0..<50 where from < text.length {
            let found = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], range: NSRange(location: from, length: text.length - from))
            guard found.location != NSNotFound else { break }
            first = first ?? found
            let before = found.location == 0 ? nil : Unicode.Scalar(text.character(at: found.location - 1))
            if before.map({ !CharacterSet.alphanumerics.contains($0) }) ?? true { return found }
            from = NSMaxRange(found)
        }
        return first ?? NSRange(location: 0, length: 0)
    }

    private static func clean(_ text: NSString, _ range: NSRange) -> String {
        text.substring(with: text.rangeOfComposedCharacterSequences(for: range)).components(separatedBy: .newlines).map(NoteName.visible).joined(separator: "\n")
    }
}
