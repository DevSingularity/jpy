import Foundation

/// One reading of the script, for the few numbers worth knowing afterwards. Nothing said is kept.
struct Take: Equatable {
    private(set) var firstWord: Int
    /// Time spent reading, without pauses or what was read again.
    private(set) var seconds: TimeInterval = 0
    /// Words the voice went past without saying them.
    var skipped: [Range<Int>] = []
    /// Words the reader jumped over on purpose.
    private var jumped: [Range<Int>] = []
    private var reached: Int
    private var startedAt: Date?

    init(from word: Int) { (firstWord, reached) = (word, word) }

    /// What is read again replaces what came after it, as it will in the final cut.
    mutating func play(from word: Int, at now: Date) {
        guard startedAt == nil else { return }
        if word < firstWord || word == firstWord && reached > word {
            self = Take(from: word)
        } else if word < reached {
            seconds *= Double(word - firstWord) / Double(reached - firstWord)
            skipped.removeAll { $0.upperBound > word }
            jumped.removeAll { $0.upperBound > word }
        } else if word > reached {
            jumped.append(reached..<word)
        }
        startedAt = now
    }

    mutating func pause(at word: Int, _ now: Date) {
        guard let startedAt else { return }
        seconds += max(0, now.timeIntervalSince(startedAt))
        reached = word
        self.startedAt = nil
    }

    func isSkipped(_ word: Int) -> Bool { skipped.contains { $0.contains(word) } }

    func speed(upTo word: Int) -> Double {
        let said = word - firstWord - (skipped + jumped).reduce(0) { $0 + $1.count }
        return Pace.speed(words: max(0, said), seconds: Int(seconds.rounded()))
    }

    /// "8 seconds over 1:30". nil without a target.
    static func compared(_ seconds: Int, to target: Int?) -> String? {
        guard let target else { return nil }
        let off = abs(seconds - target), clock = TimerFormat.clock(target)
        if off <= 2 { return "Right on \(clock)" }
        return "\(off < 60 ? "\(off) seconds" : TimerFormat.clock(off)) \(seconds > target ? "over" : "under") \(clock)"
    }
}
