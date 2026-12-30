import Foundation

/// What was heard so far in one stretch of speech. Later guesses for the same stretch replace earlier ones.
struct Heard: Equatable, Sendable {
    var stretch: Int
    var words: [String]
}

/// Finds the reader's place in the script from the words heard so far.
///
/// Each heard word scores every place in the script: matching the next word is best, skipping a few costs a little,
/// a jump costs as much as about three matching words, and words that are not in the script leave the place alone.
struct VoiceFollower {
    /// The next word to read. Equal to the word count at the end.
    private(set) var word = 0
    let wordCount: Int

    private let tokens: [Int]
    /// The script word each token came from. "25" is one word and two tokens.
    private let owners: [Int]
    private let weights: [Float]
    private let vocabulary: [String: Int]
    private let speller: SpokenForm

    private struct Belief {
        /// Best score for having just read the first n tokens.
        var scores: [Float]
        /// How many heard words in a row end at the nth token.
        var run: [Int]
        var place: Int
        /// Tokens the reader went past without saying them.
        var skipped: [Range<Int>] = []

        init(place: Int, count: Int) {
            scores = Array(repeating: -.infinity, count: count + 1)
            run = Array(repeating: 0, count: count + 1)
            self.place = place
            scores[place] = 0
            run[place] = 1
        }
    }

    private var belief: Belief
    private var stretch = 0
    private var heard: [String] = []
    /// The belief before each of the latest heard words, so a corrected guess can be taken back.
    private var undo: [Belief] = []

    private enum Cost {
        static let skippedWord: Float = 0.35
        static let extraWord: Float = 0.4
        static let wrongWord: Float = 0.6
        static let jump: Float = 3
        static let jumpBack: Float = 4
        static let jumpPerWord: Float = 0.02
    }
    private static let undoLimit = 24
    /// Corrections this small would only make the highlight flicker.
    private static let flicker = 3

    init(words: [String], locale: Locale = .current) {
        speller = SpokenForm(locale: locale)
        var tokens: [Int] = [], owners: [Int] = [], vocabulary: [String: Int] = [:], names: [String] = []
        for (index, word) in words.enumerated() {
            for form in speller.tokens(word) {
                let id = vocabulary[form] ?? names.count
                if id == names.count { vocabulary[form] = id; names.append(form) }
                tokens.append(id)
                owners.append(index)
            }
        }
        var counts = Array(repeating: 0, count: names.count)
        tokens.forEach { counts[$0] += 1 }
        let common = max(3, tokens.count / 60)
        let weight = names.indices.map { id -> Float in
            let length = names[id].first?.isCased == true ? names[id].count : 5
            return counts[id] > common || length <= 3 ? 0.4 : length == 4 ? 0.7 : 1
        }
        self.tokens = tokens
        self.owners = owners
        self.vocabulary = vocabulary
        weights = tokens.map { weight[$0] }
        wordCount = words.count
        belief = Belief(place: 0, count: tokens.count)
    }

    var isAtEnd: Bool { word >= wordCount }

    /// The reader moved the script by hand. Words heard before that no longer count.
    mutating func move(to word: Int) {
        self.word = min(max(word, 0), wordCount)
        belief = Belief(place: owners.firstIndex { $0 >= self.word } ?? tokens.count, count: tokens.count)
        undo = []
    }

    mutating func hear(_ new: Heard) {
        guard new.stretch >= stretch else { return }
        let words = new.words.flatMap(speller.tokens)
        var shared = zip(heard, words).prefix { $0 == $1 }.count
        // Some recognizers start over after a pause without saying so.
        let startedOver = heard.count >= 4 && shared * 2 < words.count && words.count * 2 <= heard.count
        if new.stretch > stretch || startedOver {
            stretch = new.stretch
            heard = []
            undo = []
            shared = 0
        }
        let oldest = heard.count - undo.count
        let keep = max(shared, oldest)
        if keep < heard.count {
            belief = undo[keep - oldest]
            undo.removeSubrange((keep - oldest)...)
        }
        // Older words may be corrected too late to matter. Only their number counts then.
        heard = Array(words.prefix(keep)) + heard[..<keep].dropFirst(words.count)
        for word in words.dropFirst(keep) { step(word) }
        show()
    }

    private mutating func step(_ word: String) {
        heard.append(word)
        undo.append(belief)
        if undo.count > Self.undoLimit { undo.removeFirst() }

        let matches = matches(for: word)
        let old = belief, best = old.scores[old.place]
        var reach = -Float.infinity
        for index in old.scores.indices {
            var score = old.scores[index] - Cost.extraWord
            var run = 0
            if index > 0 {
                let token = index - 1
                if matches.contains(tokens[token]) {
                    let distance = token - old.place, weight = weights[token]
                    let jump = (distance < 0 ? Cost.jumpBack : Cost.jump) + Cost.jumpPerWord * Float(abs(distance))
                    // On its own a common word says little. Without this, small talk creeps forward from "the" to "and".
                    let match = max(old.scores[token] + (old.run[token] > 0 ? weight : weight * weight), max(reach, best - jump) + weight * weight)
                    if match > score { (score, run) = (match, old.run[token] + 1) }
                } else {
                    score = max(score, old.scores[token] - Cost.wrongWord)
                }
            }
            reach = max(reach - Cost.skippedWord, old.scores[index])
            belief.scores[index] = score
            belief.run[index] = run
        }
        // Stays put on a tie.
        for index in old.scores.indices where belief.scores[index] > belief.scores[belief.place] { belief.place = index }
        noteSkip(from: old.place)
    }

    private mutating func noteSkip(from place: Int) {
        let new = belief.place
        if new < place { belief.skipped = belief.skipped.filter { $0.upperBound <= new } }
        // The words that proved the jump were said. The skip began before them, wherever a common one led in between.
        let run = belief.run[new], resumed = new - run
        guard new > place + 1, run > 0 else { return }
        let left = undo[max(0, undo.count - run)].place
        guard resumed > left else { return }
        belief.skipped = belief.skipped.filter { $0.upperBound <= left } + [left..<resumed]
    }

    /// Stretches of the script that were left out. A word or two is more often misheard than skipped.
    var skipped: [Range<Int>] {
        belief.skipped.compactMap { tokens in
            let words = owners[tokens.lowerBound]..<(tokens.upperBound < owners.count ? owners[tokens.upperBound] : wordCount)
            return words.count >= 3 ? words : nil
        }
    }

    private mutating func show() {
        let found = belief.place < owners.count ? owners[belief.place] : wordCount
        if found >= word || word - found > Self.flicker { word = found }
    }

    private func matches(for word: String) -> Set<Int> {
        if let id = vocabulary[word] { return [id] }
        // "presenting" for "presentation" is close enough, "the" for "then" is not.
        guard word.count >= 5 else { return [] }
        return Set(vocabulary.compactMap { other, id in
            let shared = zip(word, other).prefix { $0 == $1 }.count
            return shared >= 4 && shared * 3 >= max(word.count, other.count) * 2 ? id : nil
        })
    }
}

/// Brings script and speech to the same spelling: no case, accents or punctuation, and numbers as words.
struct SpokenForm {
    private let numbers = NumberFormatter()

    init(locale: Locale) {
        numbers.locale = locale
        numbers.numberStyle = .spellOut
    }

    func tokens(_ word: String) -> [String] {
        let plain = word.trimmingCharacters(in: .alphanumerics.inverted)
        if plain.first?.isNumber == true, let value = Double(plain.replacing(",", with: "")), let spelled = numbers.string(from: value as NSNumber) {
            return ScriptText.words(in: spelled.replacing("-", with: " ")).map(fold).filter { !$0.isEmpty }
        }
        return [fold(plain)].filter { !$0.isEmpty }
    }

    private func fold(_ word: String) -> String {
        String(word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber })
    }
}
