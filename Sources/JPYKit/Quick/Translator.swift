import Foundation
import Observation

/// One of the languages macOS translates, whatever the region.
struct TranslationLanguage: Hashable, Identifiable, Sendable {
    let id: String
    /// The way it is written where this Mac is at home, such as pt-PT.
    var regional: String?

    /// "de", and "zh-Hant" where the script makes two languages of one.
    static func key(_ identifier: String) -> String {
        let language = Locale.Language(identifier: identifier), code = language.languageCode?.identifier ?? identifier
        return code == "zh" ? "zh-\(language.script?.identifier ?? "Hans")" : code == "no" ? "nb" : code
    }

    /// In English, like the rest of jpy.
    var name: String { Self.name(id, in: Locale(identifier: "en")) }

    private static func name(_ id: String, in locale: Locale) -> String { locale.localizedString(forIdentifier: id) ?? id }

    /// In small letters, in English and in the language of this Mac.
    func typed(in locale: Locale) -> [String] {
        [Locale(identifier: "en"), locale].flatMap { locale in
            let name = Self.name(id, in: locale)
            // "Chinese, Traditional" is also "traditional chinese" and "chinese", and Norwegian has only one written form here.
            let code = id == "nb" ? "no" : String(id.prefix { $0 != "-" }), whole = locale.localizedString(forLanguageCode: code) ?? name
            return [name, name.components(separatedBy: ", ").reversed().joined(separator: " "), whole].map { $0.lowercased() }
        }
    }
}

struct TranslationPair: Hashable, Sendable {
    let source: TranslationLanguage
    let target: TranslationLanguage
    /// The one macOS translates into from this source: the regional way of writing where it can.
    var written: String

    init(source: TranslationLanguage, target: TranslationLanguage, written: String? = nil) {
        (self.source, self.target, self.written) = (source, target, written ?? target.id)
    }

    var name: String { "\(source.name) to \(target.name)" }
}

/// What macOS does for a translation. Replaced in tests.
@MainActor
struct TranslationEngine {
    enum Status { case ready, missing, unsupported }

    var languages: () async -> [String]
    var status: (_ source: String, _ target: String) async -> Status
    /// The language of a text among these identifiers, the likeliest first.
    var guess: (_ text: String, _ among: [String]) -> [(id: String, chance: Double)]
    /// True when every word is in the dictionary of that language.
    var knows: (_ text: String, _ language: String) -> Bool
    var translate: (_ text: String, _ source: String, _ target: String) async throws -> String
}

/// Translates on this Mac. Nothing of it exists before macOS 15.
@MainActor @Observable
final class Translator {
    struct Request: Equatable {
        var text: String
        /// nil when only "translate" was typed.
        var target: TranslationLanguage?
        /// Words such as "recipes in german", which can just as well be something to look for.
        var isLoose = false
    }

    enum Outcome: Equatable {
        case done(String, TranslationPair)
        /// macOS can, once the language is downloaded.
        case missing(TranslationPair)
        case same(TranslationLanguage)
        case impossible(TranslationPair)
        case unclear, tooLong, failed

        var message: String {
            switch self {
            case .done(let text, _): text
            case .missing(let pair): "\(pair.name) is not on this Mac yet"
            case .same(let language): "This is \(language.name) already"
            case .impossible(let pair): "macOS cannot translate \(pair.name)"
            case .unclear: "macOS cannot tell which language this is"
            case .tooLong: "This is too long to translate here"
            case .failed: "Could not translate this"
            }
        }
    }

    /// About ten pages.
    static let longest = 30_000

    /// By name, once somebody asked.
    private(set) var languages: [TranslationLanguage] = []
    /// The one chosen in Settings. nil follows the Mac.
    var chosen: String?
    /// What somebody pressed Return on to download. Settings brings up the question of macOS for it.
    var wanted: TranslationPair?
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored private var engine: TranslationEngine?
    @ObservationIgnored private var preferred: [String]
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private var names: [String: TranslationLanguage] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(engine: TranslationEngine?, preferred: [String] = Locale.preferredLanguages, locale: Locale = .current) {
        (self.engine, self.preferred, self.locale) = (engine, preferred, locale)
    }

    func loadDemo() { (engine, preferred, languages) = (.demo, ["en-US", "de-DE"], []) }

    /// False where nothing about translation may show.
    var isOffered: Bool { engine != nil }
    var hasLanguages: Bool { !languages.isEmpty }

    /// Asks macOS once which languages it knows.
    func load() async {
        guard let engine, !hasLanguages else { return }
        let task = loading ?? Task { take(await engine.languages()) }
        loading = task
        await task.value
        loading = nil
    }

    private func take(_ identifiers: [String]) {
        let groups = Dictionary(grouping: identifiers, by: TranslationLanguage.key)
        let mine = preferred.map { Locale.Language(identifier: $0).minimalIdentifier }
        languages = groups.map { key, variants in TranslationLanguage(id: key, regional: mine.first { variants.contains($0) && $0 != key }) }.sorted { $0.name < $1.name }
        // The first one with a name keeps it, so "chinese" is the one this Mac uses.
        let order = usual() + languages.sorted { $0.id < $1.id }
        names = Dictionary(order.flatMap { language in language.typed(in: locale).map { ($0, language) } }) { first, _ in first }
    }

    private func language(_ identifier: String) -> TranslationLanguage? {
        let key = TranslationLanguage.key(identifier)
        return languages.first { $0.id == key }
    }

    /// Where a text goes when nobody says: the first of these that it is not in already.
    private func usual() -> [TranslationLanguage] {
        let first = chosen ?? preferred.dropFirst().first
        return ([first].compactMap { $0 } + preferred + ["en"]).compactMap(language)
    }

    /// From the language of this Mac to where texts usually go. nil for a Mac with only English.
    private var usualPair: TranslationPair? {
        guard let main = preferred.compactMap(language).first ?? language("en"), let target = usual().first(where: { $0 != main }) else { return nil }
        return TranslationPair(source: main, target: target)
    }

    /// The one that is used without a choice in Settings.
    var automatic: TranslationLanguage? { language(preferred.dropFirst().first ?? "en") ?? language("en") }

    // MARK: Reading what was typed

    /// "translate good morning to german". What only ends in a language is loose. Without `hasLanguages` it says no more than that it may be one.
    func request(in query: String) -> Request? {
        guard isOffered else { return nil }
        let text = query.trimmingCharacters(in: .whitespaces), lead = "translate "
        let isAsked = text.prefix(lead.count).lowercased() == lead
        guard isAsked || text.range(of: " in ", options: .caseInsensitive) != nil else { return nil }
        // With a space in front, "translate to german" has no words yet.
        let words = isAsked ? " " + text.dropFirst(lead.count).trimmingCharacters(in: .whitespaces) : text
        for separator in isAsked ? [" to ", " into ", " in "] : [" in "] {
            guard let range = words.range(of: separator, options: [.caseInsensitive, .backwards]),
                  let target = names[words[range.upperBound...].trimmingCharacters(in: .whitespaces).lowercased()] else { continue }
            return request(String(words[..<range.lowerBound]), target, isLoose: !isAsked)
        }
        return isAsked ? request(words, nil, isLoose: false) : hasLanguages ? nil : request(words, nil, isLoose: true)
    }

    private func request(_ words: String, _ target: TranslationLanguage?, isLoose: Bool) -> Request? {
        let text = words.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”„"))
        return text.contains(where: \.isLetter) ? Request(text: text, target: target, isLoose: isLoose) : nil
    }

    // MARK: Translating

    func translate(_ text: String, to typed: TranslationLanguage? = nil) async -> Outcome {
        guard let engine else { return .failed }
        guard text.utf8.count <= Self.longest else { return .tooLong }
        await load()
        guard hasLanguages else { return .failed }
        guard let source = source(of: text, to: typed, engine) else { return .unclear }
        guard let target = typed ?? usual().first(where: { $0 != source }), target != source else { return .same(source) }
        let (pair, status) = await look(at: TranslationPair(source: source, target: target), engine)
        switch status {
        case .unsupported: return .impossible(pair)
        case .missing: return .missing(pair)
        case .ready: return (try? await engine.translate(text, source.id, pair.written)).map { .done($0, pair) } ?? .failed
        }
    }

    /// macOS knows some regions only from some languages.
    private func look(at pair: TranslationPair, _ engine: TranslationEngine) async -> (TranslationPair, TranslationEngine.Status) {
        for written in [pair.target.regional, pair.target.id].compactMap({ $0 }) {
            let status = await engine.status(pair.source.id, written)
            if status != .unsupported { return (TranslationPair(source: pair.source, target: pair.target, written: written), status) }
        }
        return (pair, .unsupported)
    }

    /// The one that matters most here, for Settings: what is asked for now, or what translations usually need.
    func usualState() async -> (pair: TranslationPair, isReady: Bool)? {
        await load()
        guard let engine, let pair = wanted ?? usualPair else { return nil }
        let (known, status) = await look(at: pair, engine)
        return status == .unsupported ? nil : (known, status == .ready)
    }

    /// One or two words fit many languages, and then the one of this Mac is the likeliest.
    private func source(of text: String, to target: TranslationLanguage?, _ engine: TranslationEngine) -> TranslationLanguage? {
        let start = String(text.prefix(1000))
        if let main = preferred.first.flatMap(language), main != target, start.split(separator: " ").count < 6, engine.knows(start, main.id) { return main }
        let guesses = engine.guess(start, languages.map(\.id))
        // Somebody who names a language does not write in it, unless there is hardly a doubt.
        return (guesses.first { $0.id != target?.id || $0.chance > 0.9 } ?? guesses.first).flatMap { language($0.id) }
    }

    /// Opens Settings, where macOS asks before it downloads anything.
    func download(_ pair: TranslationPair) {
        wanted = pair
        openSettings()
    }
}

extension TranslationEngine {
    /// For renders. Knows one sentence and lacks one language.
    static let demo = TranslationEngine(languages: { ["en", "de", "fr", "hi", "ja", "es"] }, status: { $1 == "ja" ? .missing : .ready }, guess: { _, _ in [("en", 1)] }, knows: { _, _ in true },
                                        translate: { text, _, target in
        guard target == "de" else { return text }
        return text.count > 60 ? "Vielen Dank für die schnelle Rückmeldung zur Datenschutzgrundverordnung. Die Geschwindigkeitsbegrenzung auf der Donaudampfschifffahrtsstrecke besprechen wir morgen Nachmittag mit der Rechtsabteilung, bevor die Unterlagen verschickt werden." : "Danke für die schnelle Antwort, bis morgen!"
    })
}
