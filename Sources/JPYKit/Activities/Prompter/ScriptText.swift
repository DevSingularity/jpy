import Foundation
import NaturalLanguage

/// Splits a paragraph into the words to say and the cues only to see.
enum ScriptText {
    enum Kind: Equatable { case word, cue, plain, heading }

    struct Token: Equatable {
        var range: NSRange
        var kind: Kind
    }

    /// "[pause]" or "[look at Ana]", on one line.
    private static let cue = try? NSRegularExpression(pattern: #"\[[^\[\]\n]{1,60}\]"#)

    /// "# Pricing" names the part that follows. It is shown, never read out.
    static func heading(_ paragraph: String) -> String? {
        let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines), marks = text.prefix { $0 == "#" }.count
        guard (1...6).contains(marks), text.dropFirst(marks).first?.isWhitespace == true else { return nil }
        return text.dropFirst(marks).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cues(in text: NSString) -> [NSRange] {
        cue?.matches(in: text as String, range: NSRange(location: 0, length: text.length)).map(\.range) ?? []
    }

    /// Covers the whole paragraph without gaps. Punctuation stays with the word it touches.
    static func tokens(in text: NSString) -> [Token] {
        let cues = cues(in: text)
        var marks = cues.map { Token(range: $0, kind: .cue) }
        // Both come in order, so the cues before a word are behind every later word too.
        var next = 0
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byWords, .substringNotRequired]) { _, range, _, _ in
            while next < cues.count, NSMaxRange(cues[next]) <= range.location { next += 1 }
            if next == cues.count || NSIntersectionRange(cues[next], range).length == 0 { marks.append(Token(range: range, kind: .word)) }
        }
        marks.sort { $0.range.location < $1.range.location }

        var result: [Token] = []
        var start = 0
        for (index, mark) in marks.enumerated() {
            let end = index + 1 < marks.count ? marks[index + 1].range.location : text.length
            let tail = NSRange(location: NSMaxRange(mark.range), length: end - NSMaxRange(mark.range))
            // An opening quote or bracket belongs to the word after the space.
            let space = text.rangeOfCharacter(from: .whitespaces, options: .backwards, range: tail)
            let cut = space.location == NSNotFound || index + 1 == marks.count ? end : NSMaxRange(space)
            if mark.kind == .cue {
                if start < mark.range.location { result.append(Token(range: NSRange(location: start, length: mark.range.location - start), kind: .plain)) }
                result.append(mark)
                start = NSMaxRange(mark.range)
            } else {
                result.append(Token(range: NSRange(location: start, length: cut - start), kind: .word))
                start = cut
            }
        }
        if start < text.length { result.append(Token(range: NSRange(location: start, length: text.length - start), kind: .plain)) }
        return result
    }

    /// The words to say, in order. Works for languages without spaces too.
    static func words(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).filter { heading(String($0)) == nil }.flatMap { paragraph in
            // Trimmed as in ScriptLayout, because the spaces around it can change how Chinese is split.
            let paragraph = paragraph.trimmingCharacters(in: .whitespaces) as NSString
            return tokens(in: paragraph).filter { $0.kind == .word }.map { paragraph.substring(with: $0.range) }
        }
    }

    static func withoutCues(_ text: String) -> String {
        guard let cue else { return text }
        return cue.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
    }

    /// The language the script is written in, with the reader's own region when it is their language.
    static func locale(of text: String, current: Locale = .current) -> Locale {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(withoutCues(text).prefix(2000)))
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, confidence > 0.6,
              language.rawValue.prefix(2) != current.language.languageCode?.identifier.prefix(2) ?? ""
        else { return current }
        return usual(for: language.rawValue)
    }

    /// The most common region of a language, such as es-ES for Spanish.
    static func usual(for language: String) -> Locale {
        let full = Locale.Language(identifier: Locale.Language(identifier: language).maximalIdentifier)
        return Locale(identifier: [full.languageCode?.identifier, full.region?.identifier].compactMap { $0 }.joined(separator: "-"))
    }
}
