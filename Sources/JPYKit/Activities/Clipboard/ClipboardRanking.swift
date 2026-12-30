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
    private static func quality(of needle: [UInt8], in text: [UInt8]) -> Int {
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
