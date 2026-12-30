import AppKit
import CoreText

/// The script broken into lines. Positions are in line heights from the top.
struct ScriptLayout: Equatable {
    struct Piece: Equatable {
        var text: String
        var kind: ScriptText.Kind
    }

    struct Line: Equatable {
        var text: String
        var words: Int
        var top: Double
        /// Words in the lines before this one.
        var firstWord = 0
        var pieces: [Piece] = []
        var isHeading = false
    }

    /// Somewhere to jump to or to read again from.
    struct Part: Equatable {
        /// nil when the script has no headings and the part is only a paragraph.
        var title: String?
        var word: Int
    }

    var lines: [Line] = []
    /// By heading, or by paragraph without any. The first one starts at the first word.
    var parts: [Part] = []

    /// Extra space before a paragraph, enough to take a breath.
    static let paragraphGap = 0.35

    var length: Double { lines.last.map { $0.top + 1 } ?? 0 }
    var words: Int { lines.reduce(0) { $0 + $1.words } }

    /// Line heights per second at a speed, the same for every line so the scroll stays even.
    func rate(wordsPerMinute: Double) -> Double { words > 0 ? length * wordsPerMinute / Double(words) / 60 : 0 }

    /// Words read at a position. Used to keep the place when the lines break differently.
    func word(at position: Double) -> Double {
        var before = 0
        for line in lines {
            if position < line.top + 1 { return Double(before) + max(0, position - line.top) * Double(line.words) }
            before += line.words
        }
        return Double(before)
    }

    func position(ofWord word: Double) -> Double {
        var before = 0.0
        for line in lines where line.words > 0 {
            if word < before + Double(line.words) { return line.top + max(0, word - before) / Double(line.words) }
            before += Double(line.words)
        }
        return length
    }

    /// The line being read. Between paragraphs it is the one just finished.
    func index(at position: Double) -> Int {
        max(0, (lines.firstIndex { $0.top > position } ?? lines.count) - 1)
    }

    /// Where the line before this word ends, without the heading and the space that may follow.
    func end(beforeWord word: Int) -> Double { lines.last { $0.words > 0 && $0.firstWord < word }.map { $0.top + 1 } ?? 0 }

    /// The part with this word.
    func part(at word: Int) -> Int? { parts.lastIndex { $0.word <= word } }

    static func font(size: Double) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    /// Where the line with this word is being read, so voice moves one calm line at a time.
    func readingPosition(ofWord word: Int) -> Double {
        lines.last { $0.words > 0 && $0.firstWord <= word }.map { $0.top + 0.5 } ?? 0
    }

    static func make(_ text: String, width: Double, fontSize: Double) -> ScriptLayout {
        let attributes: [NSAttributedString.Key: Any] = [.font: font(size: fontSize)]
        var lines: [Line] = [], headings: [Part] = [], paragraphs: [Part] = []
        for paragraph in text.split(whereSeparator: \.isNewline) {
            let paragraph = paragraph.trimmingCharacters(in: .whitespaces) as NSString
            guard paragraph.length > 0 else { continue }
            let word = lines.last.map { $0.firstWord + $0.words } ?? 0
            if let title = ScriptText.heading(paragraph as String) {
                headings.append(Part(title: title, word: word))
                lines.append(Line(text: title, words: 0, top: lines.last.map { $0.top + 1 + paragraphGap } ?? 0, firstWord: word,
                                  pieces: [Piece(text: title, kind: .heading)], isHeading: true))
                continue
            }
            let followsHeading = lines.last?.isHeading == true
            let tokens = ScriptText.tokens(in: paragraph)
            var breaker = LineBreaker(text: paragraph, attributes: attributes, width: width)
            var start = 0, token = 0
            while start < paragraph.length {
                let range = breaker.line(from: start)
                var pieces: [Piece] = [], words = 0
                while token < tokens.count, tokens[token].range.location < NSMaxRange(range) {
                    let shared = NSIntersectionRange(tokens[token].range, range)
                    // A word too long for one line counts where it starts.
                    let begins = shared.location == tokens[token].range.location
                    let kind = tokens[token].kind == .word && !begins ? .plain : tokens[token].kind
                    if shared.length > 0 { pieces.append(Piece(text: paragraph.substring(with: shared), kind: kind)) }
                    if kind == .word { words += 1 }
                    guard NSMaxRange(tokens[token].range) <= NSMaxRange(range) else { break }
                    token += 1
                }
                let line = paragraph.substring(with: range).trimmingCharacters(in: .whitespaces)
                let gap = start == 0 && !lines.isEmpty && !followsHeading ? paragraphGap : 0
                if let last = pieces.indices.last { while pieces[last].text.last?.isWhitespace == true { pieces[last].text.removeLast() } }
                if !line.isEmpty {
                    lines.append(Line(text: line, words: words, top: (lines.last.map { $0.top + 1 } ?? 0) + gap,
                                      firstWord: lines.last.map { $0.firstWord + $0.words } ?? 0, pieces: pieces))
                }
                start = NSMaxRange(range)
            }
            paragraphs.append(Part(title: nil, word: word))
        }
        let words = lines.last.map { $0.firstWord + $0.words } ?? 0
        if let first = headings.first, first.word > 0 { headings.insert(Part(title: "Start", word: 0), at: 0) }
        // A heading or a cue on its own has nothing to read, so the last one at a word wins.
        let parts = (headings.isEmpty ? paragraphs : headings).filter { $0.word < words }
            .reduce(into: [Part]()) { list, part in
                if list.last?.word == part.word { list.removeLast() }
                list.append(part)
            }
        return ScriptLayout(lines: lines, parts: parts)
    }
}

/// Core Text reads the whole text again for every line, so a very long paragraph goes in piece by piece.
struct LineBreaker {
    let text: NSString
    let attributes: [NSAttributedString.Key: Any]
    let width: Double
    private let pieceLength: Int
    private var piece = NSRange(location: 0, length: 0)
    private var typesetter: CTTypesetter?

    init(text: NSString, attributes: [NSAttributedString.Key: Any], width: Double, pieceLength: Int = 2000) {
        (self.text, self.attributes, self.width, self.pieceLength) = (text, attributes, width, pieceLength)
    }

    mutating func line(from start: Int) -> NSRange {
        var length = pieceLength
        while true {
            if let line = fitting(from: start) { return line }
            piece = NSRange(location: start, length: min(length, text.length - start))
            typesetter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: text.substring(with: piece), attributes: attributes))
            length *= 4
        }
    }

    /// nil when the line reaches the end of the piece, since it could go on behind it.
    private func fitting(from start: Int) -> NSRange? {
        guard let typesetter, NSLocationInRange(start, piece) else { return nil }
        let line = NSRange(location: start, length: max(1, CTTypesetterSuggestLineBreak(typesetter, start - piece.location, width)))
        return NSMaxRange(line) < NSMaxRange(piece) || NSMaxRange(piece) == text.length ? line : nil
    }
}
