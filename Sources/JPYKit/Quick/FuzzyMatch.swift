import Foundation

/// Text prepared once, so matching on each keystroke stays cheap.
struct SearchText: Sendable, Equatable {
    let characters: [Character]
    /// Offsets where a word starts, including humps such as the P in DiskPilot.
    let starts: [Int]

    init(_ text: String) {
        var characters: [Character] = [], starts: [Int] = []
        var previous: Character?
        for character in text {
            let isWord = character.isLetter || character.isNumber
            defer { previous = character }
            guard isWord else {
                if characters.last != " ", !characters.isEmpty { characters.append(" ") }
                continue
            }
            let startsWord = previous.map { !($0.isLetter || $0.isNumber) || (character.isUppercase && $0.isLowercase) } ?? true
            if startsWord { starts.append(characters.count) }
            characters.append(contentsOf: Self.fold(character))
        }
        if characters.last == " " { characters.removeLast() }
        self.characters = characters
        self.starts = starts
    }

    private static func fold(_ character: Character) -> String {
        if character.isASCII { return character.lowercased() }
        return String(character).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private var initials: [Character] { starts.map { characters[$0] } }

    /// 0...1, or nil when it does not match. `query` is prepared the same way.
    func score(_ query: SearchText) -> Double? {
        let wanted = query.characters
        guard !wanted.isEmpty, !characters.isEmpty else { return nil }
        if characters == wanted { return 1 }
        // A shorter name is the closer match for the same prefix.
        let coverage = Double(wanted.count) / Double(max(characters.count, wanted.count))
        if has(wanted, at: 0) { return 0.9 + 0.08 * coverage }
        if wanted.count > 1, initials.starts(with: wanted) { return 0.82 + 0.06 * Double(wanted.count) / Double(initials.count) }
        let words = wanted.split(separator: " ").map(Array.init)
        if words.allSatisfy({ word in starts.contains { has(word, at: $0) } }) { return 0.74 + 0.08 * coverage }
        if wanted.count > 1, characters.indices.contains(where: { has(wanted, at: $0) }) { return 0.5 + 0.1 * coverage }
        return scattered(words.flatMap { $0 })
    }

    /// The same for a query with typing mistakes. Below every real match.
    func mistakenScore(_ query: SearchText) -> Double? {
        let mine = starts.map { start in Array(characters[start...].prefix { $0 != " " }) }
        var mistakes = 0
        for word in query.characters.split(separator: " ").map(Array.init) {
            guard let least = mine.compactMap({ $0.starts(with: word) ? 0 : TypingMistake.count(word, in: $0) }).min() else { return nil }
            mistakes += least
        }
        return mistakes == 0 ? nil : 0.4 / Double(mistakes) + 0.05 * Double(query.characters.count) / Double(max(characters.count, query.characters.count))
    }

    private func has(_ word: [Character], at offset: Int) -> Bool {
        offset + word.count <= characters.count && characters[offset..<offset + word.count].elementsEqual(word)
    }

    /// Letters in order but apart. Must begin a word and stay close, or everything would match.
    private func scattered(_ wanted: [Character]) -> Double? {
        guard wanted.count > 2 else { return nil }
        var best: Double?
        for start in starts where characters[start] == wanted[0] {
            var position = start, matched = 1
            while matched < wanted.count {
                guard let next = characters[(position + 1)...].firstIndex(of: wanted[matched]) else { break }
                position = next
                matched += 1
            }
            guard matched == wanted.count else { continue }
            let density = Double(wanted.count) / Double(position - start + 1)
            if density >= 0.45 { best = max(best ?? 0, 0.2 + 0.25 * density) }
        }
        return best
    }
}
