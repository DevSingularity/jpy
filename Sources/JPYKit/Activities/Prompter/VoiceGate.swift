/// Tells somebody talking from the sounds of a room, only by how loud it is, so it works in every language.
/// It takes a level in decibels for every `step`, and is open while somebody talks.
struct VoiceGate {
    static let step = 0.02

    private(set) var isOpen = false
    /// The last levels, oldest first.
    private var levels: [Double] = []
    /// For each step of the last second, whether it was part of a syllable.
    private var voiced: [Bool] = []
    /// How many steps in a row sounded like one syllable.
    private var stretch = 0

    private static let second = 50
    /// The quietest moment of the last three seconds is the room. Speech has one between nearly any two words.
    private static let memory = 3 * second
    /// Quieter rooms all count the same, or breathing would be loud in them.
    private static let quietest = -62.0
    /// Decibels above the room, to begin and to go on.
    private static let margins = (opening: 7.0, staying: 5.0)
    /// A syllable lasts this long without falling far below its loudest moment. A key is over sooner.
    private static let (syllable, fall) = (5, 12.0)
    /// From one step to the next a syllable changes less than keys in quick succession.
    private static let jump = 4.0
    /// A fan stays level, and one that speeds up only gets louder. A voice falls by more than this again and again.
    private static let sway = 4.0
    /// Steps with a voice in the last second before it opens. It closes after a second without any, longer than a pause between words.
    private static let toOpen = 12

    mutating func hear(_ level: Double) {
        voiced.append(false)
        if voiced.count > Self.second { voiced.removeFirst() }
        // No room is that quiet, so it only means that nobody can be heard.
        if level.isFinite { compare(level) } else { stretch = 0 }
        isOpen = voiced.filter { $0 }.count >= (isOpen ? 1 : Self.toOpen)
    }

    private mutating func compare(_ level: Double) {
        let before = levels.last ?? level
        levels.append(level)
        if levels.count > Self.memory { levels.removeFirst() }
        let room = max(levels.min() ?? level, Self.quietest), quiet = room + (isOpen ? Self.margins.staying : Self.margins.opening)
        let isLoud = level > max(quiet, (levels.suffix(Self.second / 2).max() ?? level) - Self.fall)
        stretch = !isLoud ? 0 : !isOpen && abs(level - before) > Self.jump ? 1 : stretch + 1
        if stretch >= Self.syllable, sways(above: quiet) {
            for place in voiced.indices.suffix(Self.syllable) { voiced[place] = true }
        }
    }

    /// Forgets what was said, but not how loud the room is.
    mutating func close() { (isOpen, voiced, stretch) = (false, [], 0) }

    /// How far it is below the loudest moment so far, without the highest tenth, because no noise is quite even.
    private func sways(above quiet: Double) -> Bool {
        var top = -Double.infinity
        let falls = levels.suffix(Self.second).filter { $0 > quiet }.map { level in
            top = max(top, level)
            return top - level
        }.sorted()
        return !falls.isEmpty && falls[falls.count * 9 / 10] > Self.sway
    }
}
