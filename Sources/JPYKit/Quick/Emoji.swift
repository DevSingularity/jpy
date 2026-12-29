import Foundation

/// An emoji or symbol, found by typing ":" and a word.
struct Emoji: Equatable, Sendable {
    static let trigger = ":"

    var text: String
    var name: String
    /// Lowercase, from the name and from `nicknames`.
    fileprivate var words: [String]
    fileprivate var nicknames: [String]

    fileprivate init(_ text: String, name: String, nicknames: [String]? = nil) {
        self.text = text
        self.name = name
        self.nicknames = nicknames ?? EmojiWords.nicknames[text] ?? []
        words = name.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// "U+1F600", as character viewers show it.
    var code: String { text.unicodeScalars.filter { $0 != EmojiWords.colour }.map { String(format: "U+%04X", $0.value) }.joined(separator: " ") }

    /// The text after ":", or nil when the query is about something else.
    static func query(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix(trigger) else { return nil }
        let rest = text.dropFirst()
        // ":tada:" is how chat apps write it.
        return (rest.hasSuffix(trigger) ? rest.dropLast() : rest).trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Every typed word has to begin a word of the name.
    fileprivate func score(_ query: [String], whole: String) -> Double? {
        if nicknames.contains(whole) { return 1.2 }
        guard query.allSatisfy({ part in words.contains { $0.hasPrefix(part) } }) else {
            return nicknames.contains { $0.hasPrefix(whole) } ? 0.6 : nil
        }
        let exact = query.filter(words.contains).count
        return 0.4 + 0.3 * Double(exact) / Double(query.count) + 0.3 * Double(query.count) / Double(words.count)
    }
}

/// Every emoji and symbol, named by the Unicode data in macOS.
struct EmojiIndex: Sendable {
    /// Takes a moment to build, so ask for it off the main thread first.
    static let shared = EmojiIndex()

    let all: [Emoji]
    private let byText: [String: Emoji]

    private init() {
        // Dingbats and older signs come as plain text unless asked for in colour.
        let characters = EmojiWords.blocks.joined().compactMap(Unicode.Scalar.init).compactMap { scalar -> Emoji? in
            let properties = scalar.properties
            guard let name = properties.name, !properties.isEmojiModifier, !EmojiWords.isPartOfAnother(scalar), scalar != "\u{2126}" else { return nil }
            var text = String(scalar)
            if properties.isEmoji, !properties.isEmojiPresentation { text.unicodeScalars.append(EmojiWords.colour) }
            return Emoji(text, name: EmojiWords.names[text] ?? Self.readable(name))
        }
        let english = Locale(identifier: "en")
        let flags = Locale.Region.isoRegions.filter { $0.identifier.count == 2 && $0.identifier.allSatisfy(\.isLetter) }.compactMap { region -> Emoji? in
            let scalars = region.identifier.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }
            guard scalars.count == 2, let name = english.localizedString(forRegionCode: region.identifier) else { return nil }
            return Emoji(String(String.UnicodeScalarView(scalars)), name: "Flag of \(name)", nicknames: [name.lowercased()])
        }
        // Emoji before symbols, so equal matches put the likelier one first.
        all = characters.filter(\.isColourful) + flags + characters.filter { !$0.isColourful }
        byText = Dictionary(all.map { ($0.text, $0) }) { first, _ in first }
    }

    subscript(text: String) -> Emoji? { byText[text] }

    /// `habit` is added to the score. Without a query: the recent ones, then common ones.
    func matches(_ query: String, recent: [String], limit: Int, habit: (Emoji) -> Double) -> [Emoji] {
        let parts = query.split { !($0.isLetter || $0.isNumber) }.map(String.init)
        guard !query.isEmpty else {
            return (recent + EmojiWords.common.filter { !recent.contains($0) }).prefix(limit).compactMap { byText[$0] }
        }
        guard !parts.isEmpty else { return [] }
        let whole = parts.joined(separator: " ")
        let recents = Dictionary(recent.enumerated().map { ($1, $0) }) { first, _ in first }
        // What was used lately leads, whatever fits better by name.
        let found: [(emoji: Emoji, rank: Int, score: Double, index: Int)] = all.enumerated().compactMap { index, emoji in
            emoji.score(parts, whole: whole).map { (emoji, recents[emoji.text] ?? .max, $0 + habit(emoji), index) }
        }
        return found.sorted { ($0.rank, -$0.score, $0.index) < ($1.rank, -$1.score, $1.index) }.prefix(limit).map(\.emoji)
    }

    private static func readable(_ name: String) -> String {
        let text = name.lowercased()
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

private extension Emoji {
    var isColourful: Bool { text.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0 == EmojiWords.colour } }
}

/// What the Unicode names leave out.
private enum EmojiWords {
    static let colour = Unicode.Scalar(0xFE0F)!

    /// Signs, punctuation, Greek, currency, letters, arrows, maths, keys, shapes, then emoji.
    static let blocks: [ClosedRange<UInt32>] = [
        0xA1...0xAC, 0xAE...0xBF, 0xD7...0xD7, 0xF7...0xF7, 0x391...0x3A1, 0x3A3...0x3A9, 0x3B1...0x3C9, 0x2010...0x2027, 0x2030...0x205E,
        0x20A0...0x20C0, 0x2100...0x214F, 0x2150...0x215E, 0x2190...0x21FF, 0x2200...0x22FF, 0x2300...0x23FF, 0x25A0...0x25FF, 0x2600...0x27BF,
        0x2B05...0x2B07, 0x2B1B...0x2B1C, 0x2B50...0x2B55, 0x1F300...0x1F64F, 0x1F680...0x1F6FF, 0x1F7E0...0x1F7EB, 0x1F900...0x1F9FF, 0x1FA70...0x1FAFF,
        0x1F004...0x1F004, 0x1F0CF...0x1F0CF, 0x1F18E...0x1F18E, 0x1F191...0x1F19A,
    ]

    static func isPartOfAnother(_ scalar: Unicode.Scalar) -> Bool {
        // Hair styles only work after a face.
        (0x1F9B0...0x1F9B3).contains(scalar.value) || scalar.properties.generalCategory == .format
    }

    static let common = ["👍", "😂", "❤️", "🙏", "🎉", "😊", "🔥", "✅", "👀", "🤔", "👋", "😅", "🚀", "💡", "→", "✓", "€", "°", "×", "…"]

    /// Names that say something other than what people see.
    static let names = ["❤️": "Red heart", "✌️": "Victory hand", "☺️": "Smiling face", "☹️": "Frowning face", "☕": "Hot drink", "✔️": "Check mark", "✅": "Green check mark", "🙏": "Folded hands"]

    /// What people type, for the ones whose official name differs.
    static let nicknames: [String: [String]] = [
        "👍": ["yes", "ok", "good", "like", "+1"], "👎": ["no", "bad", "dislike"], "😂": ["laugh", "lol", "haha", "funny"], "🤣": ["laugh", "rofl", "lol"],
        "😅": ["phew", "nervous laugh"], "😊": ["happy", "blush", "smile"], "😀": ["happy", "smile"], "😄": ["happy", "smile"], "🙂": ["smile"], "😉": ["wink"],
        "❤️": ["love", "heart"], "😍": ["love", "heart eyes"], "🥰": ["love", "adore"], "😘": ["kiss"], "😢": ["sad", "cry"], "😭": ["cry", "sob"], "😞": ["sad"],
        "😠": ["angry", "mad"], "😡": ["angry", "furious"], "😎": ["cool"], "🤔": ["think", "hmm"], "🙄": ["eye roll"], "😱": ["scared", "shock"], "😮": ["wow", "surprised"],
        "😴": ["sleep", "tired"], "🤯": ["mind blown"], "🥳": ["party", "celebrate"], "🎉": ["party", "tada", "celebrate", "congratulations"], "🙏": ["thanks", "thank you", "please", "pray"],
        "👋": ["wave", "hello", "hi", "bye"], "👏": ["clap", "applause", "bravo"], "💪": ["strong", "muscle"], "🤝": ["deal", "agree"], "🤷": ["shrug"], "🤦": ["facepalm"],
        "👌": ["ok", "perfect"], "🤞": ["good luck", "fingers crossed"], "👀": ["look", "see"], "🔥": ["hot", "lit"], "💯": ["100", "perfect"], "✨": ["magic", "new"],
        "🚀": ["launch", "ship"], "💡": ["idea"], "🐛": ["insect"], "🚨": ["alert", "alarm"], "⚠️": ["caution"], "✅": ["done", "check", "tick", "yes"], "✔️": ["tick", "done"],
        "✓": ["tick", "check"], "❌": ["no", "wrong", "x"], "☕": ["coffee", "tea"], "🍺": ["beer"], "🍷": ["wine"], "🎂": ["cake", "birthday"], "💰": ["money"], "💀": ["dead"],
        "💩": ["poop"], "🤖": ["bot"], "🏠": ["home"], "🚗": ["car"], "✈️": ["plane", "flight", "travel"], "☀️": ["sunny"], "🌧️": ["rain"], "📈": ["growth", "up"], "📉": ["down"],
        "🔗": ["url"], "🔒": ["secure"], "🔍": ["search", "find"], "📌": ["pin"], "→": ["right arrow"], "←": ["left arrow"], "↑": ["up arrow"], "↓": ["down arrow"],
        "×": ["times", "multiply"], "÷": ["divide"], "±": ["plus or minus"], "≠": ["not equal"], "≈": ["approximately", "about"], "≤": ["less or equal"], "≥": ["greater or equal"],
        "∞": ["forever"], "°": ["degrees"], "…": ["ellipsis", "dots"], "•": ["dot"], "©️": ["copyright"], "™️": ["trademark", "tm"], "⌘": ["command"], "⌥": ["option"], "⌃": ["control"],
        "⇧": ["shift"], "↩️": ["return"], "⏎": ["enter"], "⎋": ["escape"], "Ω": ["ohm"], "π": ["pi"], "√": ["root"], "½": ["half"], "£": ["gbp"], "€": ["eur"], "¥": ["jpy"], "₹": ["inr", "rupee"],
    ]
}
