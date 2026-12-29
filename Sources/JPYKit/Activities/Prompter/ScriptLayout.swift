import AppKit
import CoreText

/// The script broken into lines. Positions are in line heights from the top.
struct ScriptLayout: Equatable {
    struct Line: Equatable {
        var text: String
        var words: Int
        var top: Double
    }

    var lines: [Line] = []

    /// Extra space before a paragraph, enough to take a breath.
    static let paragraphGap = 0.5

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

    static func font(size: Double) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    static func make(_ text: String, width: Double, fontSize: Double) -> ScriptLayout {
        let attributes: [NSAttributedString.Key: Any] = [.font: font(size: fontSize)]
        var lines: [Line] = []
        for paragraph in text.split(whereSeparator: \.isNewline) {
            let paragraph = paragraph.trimmingCharacters(in: .whitespaces) as NSString
            guard paragraph.length > 0 else { continue }
            let typesetter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: paragraph as String, attributes: attributes))
            var start = 0
            while start < paragraph.length {
                let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, width))
                let line = paragraph.substring(with: NSRange(location: start, length: count)).trimmingCharacters(in: .whitespaces)
                let gap = start == 0 && !lines.isEmpty ? paragraphGap : 0
                if !line.isEmpty { lines.append(Line(text: line, words: wordCount(line), top: (lines.last.map { $0.top + 1 } ?? 0) + gap)) }
                start += count
            }
        }
        return ScriptLayout(lines: lines)
    }

    /// Counts words in languages without spaces too.
    static func wordCount(_ text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in count += 1 }
        return count
    }
}
