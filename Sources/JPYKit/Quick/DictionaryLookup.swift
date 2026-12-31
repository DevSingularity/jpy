import CoreServices
import Foundation

/// The dictionary that comes with macOS. It works without the internet and needs no permission.
enum DictionaryLookup {
    /// The word after "define" or "meaning of". nil when something else is asked.
    static func word(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespaces)
        for lead in ["define ", "definition of ", "meaning of ", "definition "] where text.lowercased().hasPrefix(lead) {
            let word = text.dropFirst(lead.count).trimmingCharacters(in: .whitespaces)
            return word.isEmpty || word.count > 60 ? nil : word
        }
        return nil
    }

    static func definition(of word: String) async -> String? {
        await Task.detached(priority: .userInitiated) {
            DCSCopyTextDefinition(nil, word as CFString, CFRange(location: 0, length: word.utf16.count)).map { $0.takeRetainedValue() as String }
        }.value
    }

    /// One line for the list and the whole entry for the preview. macOS hands it over without any line breaks.
    static func answer(_ word: String, _ entry: String) -> QuickAnswer {
        // The word and how it is said stand between bars.
        let parts = entry.components(separatedBy: " | "), hasHead = parts.count > 2 && parts[0].count < 60 && parts[1].count < 60
        let meaning = hasHead ? parts.dropFirst(2).joined(separator: " | ") : entry
        let laidOut = meaning.replacing(#/ (?=•|\d+ (?:\[|\p{Ll}))/#, with: "\n").replacing(#/ (ORIGIN|DERIVATIVES|PHRASES|PHRASAL VERBS|USAGE)\b/#) { "\n\n\($0.1)" }
        let whole = laidOut.trimmingCharacters(in: .whitespacesAndNewlines)
        return QuickAnswer(symbol: "character.book.closed.fill", question: hasHead ? "\(parts[0]) (\(parts[1]))" : word, result: String(whole.prefix { !$0.isNewline }.prefix(160)), copy: whole, isLong: true)
    }
}
