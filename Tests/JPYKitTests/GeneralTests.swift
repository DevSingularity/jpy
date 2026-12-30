import Foundation
import Testing
@testable import JPYKit

@MainActor @Suite struct GeneralTests {
    private func values(_ pinned: [ActivityID] = []) -> PreferenceValues {
        var values = PreferenceValues()
        (values.pages, values.pinned, values.compactOrder, values.pastesDirectly) = ([Page(left: .weather)], pinned, [], false)
        return values
    }

    @Test func onlyWhatIsUsedAndMissingNeedsThePerson() {
        #expect(JPYStatus.items(for: values(), status: { _ in .notAsked }).isEmpty)
        #expect(JPYStatus.items(for: values([.calendar, .windows]), status: { _ in .granted }).isEmpty)
        #expect(JPYStatus.items(for: values([.calendar, .windows]), status: { $0 == .calendar ? .denied : .notAsked })
            == [.permission(.calendar, .denied), .permission(.accessibility, .notAsked)])
        #expect(JPYStatus.items(for: values([.windows]), status: { _ in .notAsked }, isForgotten: true, takenShortcuts: 2) == [.forgotten, .shortcutsTaken(2)])
    }

    @Test func replacingSystemAlertsNeedsAccessibility() {
        var values = values()
        values.replacesSystemAlerts = true
        #expect(WelcomePermission.needed(by: values) == [.accessibility])
        #expect(WelcomePermission.accessibility.reason(for: values).contains("volume"))
    }

    @Test func blockedCopiesMatterOnlyWhileTheyAreKept() {
        var values = values([.clipboard])
        #expect(JPYStatus.items(for: values, status: { _ in .granted }, isClipboardBlocked: true) == [.copiesBlocked])
        values.clipboardOptions.keepsHistory = false
        #expect(JPYStatus.items(for: values, status: { _ in .granted }, isClipboardBlocked: true).isEmpty)
    }

    @Test func refusingAccessibilityLeadsToSystemSettings() async {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values = values([.windows])
        var asked: [WelcomePermission] = []
        let status = JPYStatus(services: services, access: WelcomeAccess { _ in .notAsked } request: { asked.append($0) })
        #expect(status.items == [.permission(.accessibility, .notAsked)] && asked.isEmpty, "looking asks nothing")
        await status.ask(for: .accessibility)
        #expect(status.items == [.permission(.accessibility, .denied)] && asked == [.accessibility])
    }

    @Test(arguments: ["permissions", "backup", "move to another mac", "report a bug", "restore"])
    func peopleFindItByWhatTheyCallIt(query: String) { #expect(SettingsIndex.hits(for: query).contains { $0.section == .general }) }
}

@Suite final class BackupTests {
    private let root = URL.temporaryDirectory.appending(path: "jpy-backup-\(UUID().uuidString)")
    private var mac: URL { root.appending(path: "mac") }
    private var other: URL { root.appending(path: "other") }

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    private func write(_ text: String, _ name: String, in folder: URL) throws {
        let url = folder.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    private func read(_ name: String, in folder: URL) -> String? { try? String(contentsOf: folder.appending(path: name), encoding: .utf8) }
    private func contents(_ folder: URL) -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) }

    private func filled() throws -> (AppBackup, MemoryDefaults) {
        for (name, text) in ["note.txt": "one", "notes/note-2.txt": "two", "notes/last.json": "{}", "countdowns.json": "[]", "unsent-tasks.json": "[]", "clipboard/history.sqlite": "secret", "notes/mine.md": "x"] {
            try write(text, name, in: mac)
        }
        let defaults = MemoryDefaults()
        defaults.stored = ["preferences": Data("{}".utf8), "timer.focus": Data("[]".utf8), "accessibilityBuild": "abc", "connected": ["github"]]
        return (try AppBackup(folder: mac, defaults: defaults), defaults)
    }

    @Test func itHoldsWhatThePersonMadeAndNothingPrivateToTheMac() throws {
        let (backup, _) = try filled()
        #expect(Set(backup.files.keys) == ["note.txt", "notes/note-2.txt", "notes/last.json", "countdowns.json"])
        #expect(Set(backup.settings.keys) == ["preferences", "timer.focus"] && backup.noteCount == 2)
        #expect(try AppBackup(backup.data) == backup)
    }

    @Test func exportedBackupIncludesSavedLinksAndPickedColours() throws {
        try write("[]", "links.json", in: mac)
        let defaults = MemoryDefaults()
        let colours = Data("[1,2,3]".utf8)
        defaults.set(colours, forKey: ColorPicker.key)
        let original = try AppBackup(folder: mac, defaults: defaults)
        let decoded = try AppBackup(original.data)
        #expect(decoded.files["links.json"] == Data("[]".utf8))
        #expect(decoded.settings[ColorPicker.key] == colours)
    }

    @Test func anotherMacGetsAllOfItAndKeepsWhatItHad() throws {
        let (backup, _) = try filled(), defaults = MemoryDefaults()
        defaults.stored = ["preferences": Data("old".utf8), "tools.colors": Data("red".utf8), "accessibilityBuild": "here"]
        for (name, text) in ["note.txt": "mine", "notes/note-7.txt": "seven", "clipboard/history.sqlite": "copies", "notes/mine.md": "stays"] { try write(text, name, in: other) }

        let kept = try backup.restore(to: other, defaults: defaults)
        #expect(read("note.txt", in: other) == "one" && read("notes/note-2.txt", in: other) == "two")
        #expect(read("notes/note-7.txt", in: other) == nil, "a note from before does not mix with the restored ones")
        #expect(read("clipboard/history.sqlite", in: other) == "copies" && read("notes/mine.md", in: other) == "stays")
        #expect(defaults.data(forKey: "preferences") == Data("{}".utf8) && defaults.data(forKey: "tools.colors") == nil && defaults.string(forKey: "accessibilityBuild") == "here")

        // The way back.
        try AppBackup(contentsOf: kept).restore(to: other, defaults: defaults, now: .now + 5)
        #expect(read("note.txt", in: other) == "mine" && read("notes/note-7.txt", in: other) == "seven" && read("notes/note-2.txt", in: other) == nil)
        #expect(defaults.data(forKey: "preferences") == Data("old".utf8) && defaults.data(forKey: "tools.colors") == Data("red".utf8))
    }

    @Test func aFreshMacHasNoFolderYet() throws {
        let (backup, _) = try filled()
        try backup.restore(to: other, defaults: MemoryDefaults())
        #expect(read("notes/note-2.txt", in: other) == "two")
        #expect(try FileManager.default.attributesOfItem(atPath: other.path)[.posixPermissions] as? Int == 0o700)
    }

    @Test func aRestoreThatFailsHalfwayPutsEverythingBack() throws {
        let (backup, _) = try filled(), defaults = MemoryDefaults()
        defaults.stored = ["preferences": Data("old".utf8)]
        try write("mine", "note.txt", in: other)
        // A file where the folder for the other notes has to go.
        try write("in the way", "notes", in: other)
        #expect(throws: (any Error).self) { try backup.restore(to: other, defaults: defaults) }
        #expect(read("note.txt", in: other) == "mine" && read("countdowns.json", in: other) == nil && read("notes", in: other) == "in the way")
        #expect(defaults.data(forKey: "preferences") == Data("old".utf8))
    }

    @Test func aFileThatCannotBeReadStopsTheBackup() throws {
        try FileManager.default.createDirectory(at: mac.appending(path: "scripts.json"), withIntermediateDirectories: true)
        #expect(throws: AppBackup.Failure.unreadable("scripts.json")) { try AppBackup(folder: self.mac, defaults: MemoryDefaults()) }
    }

    @Test func namesThatLeadElsewhereAreRefused() throws {
        for name in ["../outside.txt", "/tmp/x", "notes/../../x", "notes/note-2.txt/../../../x", "clipboard/history.sqlite"] {
            let text = #"{"format":"jpy-backup","version":1,"made":0,"files":{"\#(name)":"aGk="},"settings":{}}"#
            #expect(throws: AppBackup.Failure.notABackup) { try AppBackup(Data(text.utf8)) }
        }
        let settings = #"{"format":"jpy-backup","version":1,"made":0,"files":{},"settings":{"connected":"aGk="}}"#
        #expect(throws: AppBackup.Failure.notABackup) { try AppBackup(Data(settings.utf8)) }
    }

    @Test func aNewerBackupAsksForAnUpdate() throws {
        let newer = try #require(AppVersion("2.0")), older = try #require(AppVersion("1.9"))
        let data = try AppBackup(folder: mac, defaults: MemoryDefaults(), app: newer).data
        #expect(throws: AppBackup.Failure.tooNew) { try AppBackup(data, current: older) }
        #expect(try AppBackup(data, current: newer).app == newer)
        #expect(throws: AppBackup.Failure.tooNew) { try AppBackup(Data(#"{"format":"jpy-backup","version":2}"#.utf8)) }
        #expect(throws: AppBackup.Failure.notABackup) { try AppBackup(Data("{}".utf8)) }
    }
}
