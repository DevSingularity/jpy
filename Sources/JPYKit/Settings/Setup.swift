import Foundation

/// A named arrangement with its options, such as "Work" or "Recording".
struct Setup: Codable, Identifiable, Equatable {
    static let limit = 12
    static let nameLimit = 40

    var id = UUID()
    var name: String
    /// nil waits for you to choose it. Stays out of exports.
    var moment: SetupMoment?
    /// JSON by path. Kept as data, so setups saved by another version still load.
    private var saved: Data

    init(name: String, fields: PreferenceFields) {
        self.name = Self.cleaned(name)
        saved = Self.data(fields)
    }

    var fields: PreferenceFields { (try? JSONSerialization.jsonObject(with: saved)) as? PreferenceFields ?? [:] }

    fileprivate mutating func save(_ fields: PreferenceFields) { saved = Self.data(fields) }

    private static func data(_ fields: PreferenceFields) -> Data {
        let shared = fields.filter { !PreferenceValues.personal.contains($0.key) }
        return (try? JSONSerialization.data(withJSONObject: shared, options: .sortedKeys)) ?? Data()
    }

    /// One readable line. A name can come from someone else's file.
    static func cleaned(_ name: String) -> String {
        let plain = String(String.UnicodeScalarView(name.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint || $0 == "\u{200D}" || $0 == "\u{FE0F}" }
            .map { $0.properties.generalCategory == .control || $0.properties.isWhitespace ? " " : $0 }))
        // One character can hold any number of accents. The longest emoji have 14 parts.
        let short = plain.split(separator: " ").joined(separator: " ").prefix(nameLimit).map { String(String.UnicodeScalarView($0.unicodeScalars.prefix(16))) }
        let line = short.joined().trimmingCharacters(in: .whitespaces)
        let isVisible = line.unicodeScalars.contains { !$0.properties.isDefaultIgnorableCodePoint && ![.nonspacingMark, .enclosingMark].contains($0.properties.generalCategory) }
        return isVisible ? line : "Setup"
    }
}

extension PreferenceValues {
    /// Saves things as they are now under a name, and uses it from here on.
    mutating func addSetup(named name: String) {
        guard setups.count < Setup.limit else { return }
        saveActiveSetup()
        let setup = Setup(name: freeName(name), fields: fields)
        setups.append(setup)
        activeSetup = setup.id
    }

    /// Adds one from a file. Nothing changes until someone switches to it.
    mutating func addSetup(_ file: SetupFile) -> Setup.ID? {
        guard setups.count < Setup.limit else { return nil }
        let setup = Setup(name: freeName(file.name), fields: file.fields)
        setups.append(setup)
        return setup.id
    }

    /// The setup you leave remembers how you left it.
    mutating func switchTo(_ id: Setup.ID) {
        guard id != activeSetup, let next = setups.first(where: { $0.id == id }) else { return }
        saveActiveSetup()
        self = setting(next.fields.filter { !Self.personal.contains($0.key) })
        activeSetup = id
    }

    mutating func renameSetup(_ id: Setup.ID, to name: String) {
        guard let index = setups.firstIndex(where: { $0.id == id }), Setup.cleaned(name) != setups[index].name else { return }
        setups[index].name = freeName(name, except: id)
    }

    /// Your pages and options stay as they are.
    mutating func removeSetup(_ id: Setup.ID) {
        setups.removeAll { $0.id == id }
        if activeSetup == id { activeSetup = nil }
        // Taken back, it still knows which setup was there before it.
        if setupVisit?.setup == id { setupVisit = nil }
    }

    /// After a deletion was taken back.
    mutating func putBack(_ setup: Setup, at index: Int) {
        var setup = setup
        setup.name = freeName(setup.name)
        setups.insert(setup, at: min(index, setups.count))
    }

    /// As it would look when switched to. The active one follows every change.
    func previewing(_ setup: Setup) -> PreferenceValues {
        setup.id == activeSetup ? self : setting(setup.fields.filter { !Self.personal.contains($0.key) })
    }

    private mutating func saveActiveSetup() {
        guard let index = setups.firstIndex(where: { $0.id == activeSetup }) else { return }
        setups[index].save(fields)
    }

    private func freeName(_ name: String, except id: Setup.ID? = nil) -> String {
        let name = Setup.cleaned(name), taken = Set(setups.filter { $0.id != id }.map(\.name))
        guard taken.contains(name) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !taken.contains($0) }!
    }
}
