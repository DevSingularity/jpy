import Foundation

/// Finds the word somebody meant. Used only when nothing matches what was typed, so it never pushes a real match down.
enum TypingMistake {
    /// Short words are too close to each other: "mars" is not a slip for Maps. Two swapped letters are a slip in any word.
    static func allowed(_ length: Int) -> Int { length < 5 ? 0 : length < 8 ? 1 : 2 }

    /// How many letters are missing, extra, wrong or swapped at the start of `word`. nil when it is another word.
    static func count<Letter: Equatable>(_ typed: [Letter], in word: [Letter]) -> Int? {
        guard typed.count > 3, word.count > 2 else { return nil }
        // The first letter is nearly always right.
        guard typed[0] == word[0] || typed[0] == word[1] && typed[1] == word[0] else { return nil }
        let allowed = allowed(typed.count)
        guard typed.count <= word.count + allowed else { return nil }
        if allowed == 0 { return isSwapped(typed, word) ? 1 : nil }
        let word = word.prefix(typed.count + allowed)
        var before: [Int] = [], last = Array(0...word.count)
        for row in 1...typed.count {
            var next = [row]
            for column in 1...word.count {
                let isSame = typed[row - 1] == word[column - 1]
                var best = min(last[column] + 1, next[column - 1] + 1, last[column - 1] + (isSame ? 0 : 1))
                if row > 1, column > 1, typed[row - 1] == word[column - 2], typed[row - 2] == word[column - 1] { best = min(best, before[column - 2] + 1) }
                next.append(best)
            }
            (before, last) = (last, next)
        }
        // The rest of the word may not be typed yet.
        return last.min().flatMap { $0 <= allowed ? $0 : nil }
    }

    private static func isSwapped<Letter: Equatable>(_ typed: [Letter], _ word: [Letter]) -> Bool {
        guard word.count >= typed.count, let first = typed.indices.first(where: { typed[$0] != word[$0] }), first + 1 < typed.count else { return false }
        return typed[first] == word[first + 1] && typed[first + 1] == word[first] && typed[(first + 2)...].elementsEqual(word[(first + 2)..<typed.count])
    }
}
