import Foundation

/// Matches every word of a query, best match first, newest first among equals.
enum ClipboardRanking {
    /// Lower case without accents, as bytes, so searching ten thousand items takes a few milliseconds.
    static func fold(_ text: String) -> [UInt8] {
        Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).utf8)
    }

    /// `items` must be newest first.
    static func matches(_ query: String, in items: [ClipboardItem], groups: [ClipboardGroup] = []) -> [ClipboardItem] {
        let phrase = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !phrase.isEmpty else { return items }
        let words = phrase.split(separator: 32).map(Array.init)
        let matchingGroups = Set(groups.filter { quality(of: phrase, in: fold($0.name)) > 1 }.map(\.id))
        var sources: [String: Bool] = [:]
        // Places, because copying ten thousand items takes longer than finding them.
        var tiers: [Int: [Int]] = [:]
        for place in items.indices {
            var score = score(phrase, words, in: items[place].searchText)
            if score == nil {
                // "slack" finds everything copied from Slack, and "work" everything in Work, below real matches.
                let name = items[place].source.name
                let isSource = sources[name] ?? (quality(of: phrase, in: fold(name)) > 1)
                sources[name] = isSource
                score = isSource || items[place].group.map(matchingGroups.contains) == true ? 0 : nil
            }
            if let score { tiers[score, default: []].append(place) }
        }
        return tiers.keys.sorted(by: >).flatMap { tiers[$0]!.map { items[$0] } }
    }

    /// What was probably meant, for when nothing matches. Fewest mistakes first, newest first among equals.
    static func close(to query: String, in items: [ClipboardItem]) -> [ClipboardItem] {
        let words = fold(query).split { !isWordByte($0) }.map { Slip(Array($0)) }
        guard words.contains(where: { !$0.pieces.isEmpty }) else { return [] }
        var tiers: [Int: [Int]] = [:]
        for place in items.indices {
            let text = items[place].searchText
            var mistakes = 0
            let isMeant = words.allSatisfy { word in
                if quality(of: word.typed, in: text) > 1 { return true }
                guard let count = word.mistakes(in: text) else { return false }
                mistakes += count
                return true
            }
            if isMeant { tiers[mistakes, default: []].append(place) }
        }
        return tiers.keys.sorted().flatMap { tiers[$0]!.map { items[$0] } }
    }

    /// One typed word. Some part of it is always right, so looking for the parts skips nearly every copy at the speed of an ordinary search.
    private struct Slip {
        let typed: [UInt8]
        let pieces: [[UInt8]]

        init(_ typed: [UInt8]) {
            self.typed = typed
            pieces = Self.pieces(of: typed)
        }

        private static func pieces(of typed: [UInt8]) -> [[UInt8]] {
            guard typed.count > 3 else { return [] }
            func swapped(_ place: Int) -> [UInt8] {
                var word = typed
                word.swapAt(place, place + 1)
                return word
            }
            let count = TypingMistake.allowed(typed.count) + 1
            guard count > 1 else { return (0..<typed.count - 1).map(swapped) }
            let edges = (0...count).map { typed.count * $0 / count }
            // Swapped letters on both sides of the only cut spoil both halves.
            return zip(edges, edges.dropFirst()).map { Array(typed[$0..<$1]) } + (count == 2 ? [swapped(edges[1] - 1)] : [])
        }

        func mistakes(in text: [UInt8]) -> Int? {
            text.withUnsafeBytes { hay -> Int? in
                guard let base = hay.baseAddress else { return nil }
                for piece in pieces {
                    var offset = 0
                    // A few places are enough. A piece that is everywhere says little.
                    for _ in 0..<24 where offset < hay.count {
                        guard let hit = memmem(base + offset, hay.count - offset, piece, piece.count) else { break }
                        let position = base.distance(to: UnsafeRawPointer(hit))
                        offset = position + 1
                        var start = position
                        while start > 0, position - start <= typed.count + 1, isWordByte(hay[start - 1]) { start -= 1 }
                        guard position - start <= typed.count + 1, start + 1 < hay.count, hay[start] == typed[0] || hay[start + 1] == typed[0] else { continue }
                        var end = position
                        while end < hay.count, end - start < typed.count + 2, isWordByte(hay[end]) { end += 1 }
                        // The first is enough. Looking on for a closer one takes long where every copy has the word.
                        if let count = TypingMistake.count(typed, in: Array(hay[start..<end])) { return count }
                    }
                }
                return nil
            }
        }
    }

    private static func score(_ phrase: [UInt8], _ words: [[UInt8]], in text: [UInt8]) -> Int? {
        let whole = quality(of: phrase, in: text)
        if whole > 0 { return whole + 3 }
        guard words.count > 1 else { return nil }
        var worst = 3
        for word in words {
            let quality = quality(of: word, in: text)
            guard quality > 0 else { return nil }
            worst = min(worst, quality)
        }
        return worst
    }

    /// 3 at the very start, 2 at the start of a word, 1 anywhere, 0 when absent.
    static func quality(of needle: [UInt8], in text: [UInt8]) -> Int {
        text.withUnsafeBytes { hay in
            guard let base = hay.baseAddress, needle.count <= hay.count else { return 0 }
            var offset = 0, best = 0
            // A few tries are enough to find a word start in ordinary text.
            for _ in 0..<8 {
                guard let hit = memmem(base + offset, hay.count - offset, needle, needle.count) else { break }
                let position = base.distance(to: UnsafeRawPointer(hit))
                if position == 0 { return 3 }
                if !isWordByte(hay[position - 1]) { return 2 }
                best = 1
                offset = position + 1
            }
            return best
        }
    }

    private static func isWordByte(_ byte: UInt8) -> Bool {
        (97...122).contains(byte) || (48...57).contains(byte) || byte >= 128
    }
}
