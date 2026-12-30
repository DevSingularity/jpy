import Foundation
import Testing
@testable import JPYKit

/// Never touches disk.
private final class MemoryDefaults: UserDefaults {
    var stored: [String: Data] = [:]
    override func data(forKey key: String) -> Data? { stored[key] }
    override func set(_ value: Any?, forKey key: String) { stored[key] = value as? Data }
}

struct SettingsSetupTests {
    private func file(_ options: [String: Any], version: Int = 1, name: String = "Work") throws -> SetupFile {
        try SetupFile(JSONSerialization.data(withJSONObject: ["format": "jpy-setup", "version": version, "name": name, "options": options]))
    }

    private func failure(_ make: () throws -> SetupFile) -> SetupFile.Failure? {
        do { _ = try make(); return nil } catch { return error as? SetupFile.Failure }
    }

    // MARK: Fields

    @Test func readingAndWritingNothingChangesNothing() {
        var values = PreferenceValues()
        #expect(values.setting([:]) == values)
        #expect(values.setting(values.fields) == values)
        values.pages = [Page(left: .notes, right: nil)]
        values.prompterOptions.isMirrored = true
        #expect(PreferenceValues().setting(values.fields) == values)
    }

    @Test func resettingAComponentLeavesTheOthersAndPersonalThingsAlone() {
        var values = PreferenceValues()
        values.focusMinutes = 50
        values.timerOptions.startsBreaks.toggle()
        values.clocksOptions.closedShowsPeriod.toggle()
        #expect(!values.customized(.timer).isEmpty)
        let before = values
        values.reset(.timer)
        #expect(values.customized(.timer).isEmpty)
        #expect(values.focusMinutes == PreferenceValues().focusMinutes)
        #expect(values.clocksOptions == before.clocksOptions && values.pages == before.pages)
        for activity in ActivityID.allCases { values.reset(activity) }
        #expect(values.fields.filter { PreferenceValues.personal.contains($0.key) } as NSDictionary == before.fields.filter { PreferenceValues.personal.contains($0.key) } as NSDictionary)
    }

    @MainActor @Test func undoTakesBackOnlyThatChange() {
        let preferences = Preferences(defaults: nil), navigation = SettingsNavigation()
        preferences.values.focusMinutes = 50
        navigation.perform("Reset", on: preferences, touching: ActivityID.timer.owns) { $0.reset(.timer) }
        preferences.values.calmMotion = true
        navigation.takeBack(on: preferences)
        #expect(preferences.values.focusMinutes == 50 && preferences.values.calmMotion)
        #expect(navigation.undo == nil)
        navigation.perform("Nothing", on: preferences, touching: { _ in true }) { _ in }
        #expect(navigation.undo == nil)
    }

    /// Undo stays on screen, so other things can change before someone clicks it.
    @MainActor @Test func undoKeepsWhatChangedSince() throws {
        let preferences = Preferences(defaults: nil), navigation = SettingsNavigation()
        for name in ["Old", "Work"] { preferences.values.addSetup(named: name) }
        let old = preferences.values.setups[0].id
        let delete: (Setup.ID) -> Void = { id in
            navigation.perform("Deleted", on: preferences, touching: ["setups", "activeSetup"].contains) { $0.removeSetup(id) }
        }
        delete(old)
        _ = preferences.values.addSetup(try file(["calmMotion": true], name: "Imported"))
        #expect(navigation.canTakeBack(on: preferences))
        navigation.takeBack(on: preferences)
        #expect(preferences.values.setups.map(\.name) == ["Old", "Work", "Imported"])

        // No room any more, so nothing is offered and nothing newer goes.
        delete(old)
        while preferences.values.setups.count < Setup.limit { _ = preferences.values.addSetup(try file(["calmMotion": true])) }
        let full = preferences.values
        #expect(!navigation.canTakeBack(on: preferences))
        navigation.takeBack(on: preferences)
        #expect(preferences.values == full)

        navigation.perform("Removed", on: preferences, touching: SetupFile.arrangement.contains) { $0.remove(.calendar) }
        preferences.values.pages.append(Page(left: .notes, right: nil))
        let pages = preferences.values.pages
        navigation.takeBack(on: preferences)
        #expect(preferences.values.pages == pages && preferences.values.compactOrder.contains(.calendar))
    }

    // MARK: Setups

    @Test func aSetupRemembersHowYouLeftIt() {
        var values = PreferenceValues()
        values.addSetup(named: "Work")
        let work = values.activeSetup!
        values.addSetup(named: "Travel")
        let travel = values.activeSetup!
        values.pages = [Page(left: .clocks, right: nil)]
        values.calmMotion = true
        values.switchTo(work)
        #expect(!values.calmMotion && values.pages.map(\.left) == PreferenceValues().pages.map(\.left))
        values.switchTo(travel)
        #expect(values.calmMotion && values.pages.map(\.left) == [.clocks])
        values.removeSetup(travel)
        #expect(values.activeSetup == nil && values.calmMotion)
    }

    @Test func namesAreUniqueShortAndPlain() {
        var values = PreferenceValues()
        for _ in 0..<20 { values.addSetup(named: "Work") }
        #expect(values.setups.count == Setup.limit && Set(values.setups.map(\.name)).count == Setup.limit)
        values.renameSetup(values.setups[1].id, to: "Work")
        #expect(values.setups[1].name == "Work 2")
        #expect(Setup.cleaned("  a\n\u{202E}b\u{0000}\tc ") == "a b c")
        #expect(Setup.cleaned("\u{200B}") == "Setup")
        for blank in ["\u{200D}", "\u{FE0F}\u{200D}", "\u{301}\u{302}"] { #expect(Setup.cleaned(blank) == "Setup") }
        // One letter can carry any number of accents, and would cover the window.
        #expect(Setup.cleaned("a" + String(repeating: "\u{301}", count: 50_000)).unicodeScalars.count <= 16)
        #expect(Setup.cleaned("Trip 👩‍👩‍👧‍👦 é 🏴󠁧󠁢󠁳󠁣󠁴󠁿 日本").hasPrefix("Trip 👩‍👩‍👧‍👦 é"))
        #expect(Setup.cleaned(String(repeating: "x", count: 900)).count == Setup.nameLimit)
    }

    @MainActor @Test func preferencesSavedBeforeSetupsStillLoad() {
        let defaults = MemoryDefaults()
        let preferences = Preferences(defaults: defaults)
        preferences.values.focusMinutes = 42
        preferences.values.addSetup(named: "Work")
        preferences.flush()
        #expect(Preferences(defaults: defaults).values == preferences.values)
        #expect(PreferenceValues().setting(preferences.values.fields.filter { !["setups", "activeSetup"].contains($0.key) }).setups.isEmpty)
    }

    // MARK: Files

    @Test func aFileBringsBackPagesAndOptions() throws {
        var values = PreferenceValues()
        values.pages = [Page(left: .notes, right: .clocks)]
        values.pinned = [.tools]
        values.focusMinutes = 45
        let read = try SetupFile(SetupFile(Setup(name: "Work", fields: values.fields)).data)
        #expect(read.name == "Work" && read.skipped == 0)
        let applied = PreferenceValues().setting(read.fields)
        #expect(applied.pages.map(\.left) == [.notes] && applied.pages.map(\.right) == [.clocks] && applied.pages[0].id != values.pages[0].id)
        #expect(applied.pinned == [.tools] && applied.focusMinutes == 45)
    }

    /// Fills every text and list with a secret and looks for it in the file.
    @Test func aFileNeverHoldsAnythingPersonal() throws {
        let secret = "secret-7421"
        var fields = PreferenceValues().fields
        for (path, value) in fields {
            switch value {
            case is String, is NSNull: fields[path] = secret
            case is [Any]: fields[path] = [secret, ["name": secret, "command": secret]]
            default: break
            }
        }
        fields["future.token"] = secret
        let data = SetupFile(Setup(name: "Work", fields: fields)).data
        #expect(!String(decoding: data, as: UTF8.self).contains(secret))
        #expect(PreferenceValues.personal.isDisjoint(with: SetupFile.rules.keys))
        #expect(!SetupFile.rules.keys.contains { path in ["command", "place", "clock", "repositor", "ignored", "name", "token", "shortcut"].contains { path.lowercased().hasSuffix($0) } })
    }

    @Test func everyRuleMatchesAnOption() {
        let known = Set(PreferenceValues().fields.keys)
        #expect(Set(SetupFile.rules.keys).subtracting(known).isEmpty)
        let numbers = PreferenceValues().fields.filter { ($0.value as? NSNumber).map { CFGetTypeID($0) != CFBooleanGetTypeID() } ?? false }
        for path in numbers.keys { if case .any = SetupFile.rules[path] { Issue.record("\(path) is a number without a range") } }
    }

    @Test func filesFromElsewhereAreNotTrusted() throws {
        #expect(failure { try SetupFile(Data(count: SetupFile.sizeLimit + 1)) } == .tooLarge)
        #expect(failure { try SetupFile(Data("[1]".utf8)) } == .notASetup)
        #expect(failure { try SetupFile(Data(#"{"format":"jpy-setup","version":"1","options":{}}"#.utf8)) } == .notASetup)
        #expect(failure { try file(["calmMotion": true], version: 2) } == .tooNew)
        #expect(failure { try file(["scriptOptions.command": "rm -rf /"]) } == .empty)

        let hostile = try file([
            "calmMotion": true, "hoverDelay": 1e308, "focusMinutes": -5, "breakMinutes": "5", "timerOptions.endSound": "/etc/passwd", "opensOnHover": 7,
            "pages": [["left": "notes", "right": "notes"], ["left": "gone"], ["left": "timer"], "x"], "pinned": Array(repeating: "tools", count: 50) + ["shelf"],
            "compactOrder": ["notes", "timer"], "setups": [], "activeSetup": "x", "unknown": 1,
        ], name: "\u{202E}evil\n")
        #expect(hostile.name == "evil")
        #expect(Set(hostile.fields.keys) == ["calmMotion", "pages", "pinned", "compactOrder"])
        #expect(hostile.skipped == 8)
        let applied = PreferenceValues().setting(hostile.fields)
        #expect(applied.pages.map(\.left) == [.notes, .timer] && applied.pinned == [.tools, .shelf] && applied.compactOrder == [.timer])
    }

    @Test func importingChangesNothingUntilItIsUsed() throws {
        var values = PreferenceValues()
        let added = values.addSetup(try file(["calmMotion": true]))
        let id = try #require(added)
        #expect(!values.calmMotion && values.activeSetup == nil)
        values.switchTo(id)
        #expect(values.calmMotion)
    }

    @Test func foldersAndMissingFilesAreRefused() {
        #expect(failure { try SetupFile(contentsOf: FileManager.default.temporaryDirectory) } == .notASetup)
        #expect(failure { try SetupFile(contentsOf: URL(fileURLWithPath: "/dev/zero")) } == .notASetup)
    }

    @Test func namesCannotLeaveTheFolder() {
        #expect(SetupDocument(file: SetupFile(Setup(name: "../a:b", fields: [:]))).fileName == "-a-b")
    }
}
