import AppKit
import SwiftUI
import Testing
@testable import JPYKit

@MainActor @Suite struct GeneralTests {
    private func values(_ pinned: [ActivityID] = []) -> PreferenceValues {
        var values = PreferenceValues()
        (values.pages, values.pinned, values.compactOrder, values.pastesDirectly) = ([Page(left: .weather)], pinned, [], false)
        return values
    }

    @Test func onlyWhatIsUsedAndMissingNeedsThePerson() {
        #expect(JPYStatus.items(for: values(), status: { _ in .notAsked }).needed.isEmpty)
        #expect(JPYStatus.items(for: values([.calendar, .windows]), status: { _ in .granted }).needed.isEmpty)
        let some = JPYStatus.items(for: values([.calendar, .windows]), status: { $0 == .calendar ? .denied : .notAsked })
        #expect(some.needed == [.permission(.calendar, .denied)] && some.optional == [.permission(.accessibility, .notAsked)])
        #expect(JPYStatus.items(for: values([.windows]), status: { _ in .notAsked }, isForgotten: true, takenShortcuts: 2).needed == [.forgotten, .shortcutsTaken(2)])
    }

    @Test func replacingSystemAlertsNeedsAccessibility() {
        var values = values()
        values.replacesSystemAlerts = true
        #expect(WelcomePermission.needed(by: values) == [.accessibility])
        #expect(WelcomePermission.accessibility.reason(for: values).contains("volume"))
    }

    @Test func blockedCopiesMatterOnlyWhileTheyAreKept() {
        var values = values([.clipboard])
        #expect(JPYStatus.items(for: values, status: { _ in .granted }, isClipboardBlocked: true).needed == [.copiesBlocked])
        values.clipboardOptions.keepsHistory = false
        #expect(JPYStatus.items(for: values, status: { _ in .granted }, isClipboardBlocked: true).needed.isEmpty)
    }

    @Test func refusingAccessibilityLeadsToSystemSettings() async {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values = values([.windows])
        var asked: [WelcomePermission] = []
        let status = JPYStatus(services: services, access: WelcomeAccess { _ in .notAsked } request: { asked.append($0) })
        #expect(status.optional == [.permission(.accessibility, .notAsked)] && status.items.isEmpty && asked.isEmpty, "looking asks nothing")
        await status.ask(for: .accessibility)
        #expect(status.items == [.permission(.accessibility, .denied)] && status.optional.isEmpty && asked == [.accessibility])
    }

    /// Somebody new, who went through Welcome without allowing anything.
    @Test func whatNobodyAskedForIsNotAWarning() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values.pinned = [.windows, .tasks, .clipboard]
        #expect(JPYStatus(services: services, access: .sample()).items.isEmpty)
        // Refused, or turned off after it worked.
        #expect(JPYStatus(services: services, access: .sample([.calendar: .denied])).items == [.permission(.calendar, .denied)])
        // Turned on by hand, and it does nothing without.
        services.preferences.values.replacesSystemAlerts = true
        #expect(JPYStatus(services: services, access: .sample()).items == [.permission(.accessibility, .notAsked)])
    }

    @Test func thePageOffersItQuietly() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        let texts = AccessibilityTree.read(Form { GeneralSettings(services: services, navigation: SettingsNavigation(), access: .sample()) }.formStyle(.grouped), size: CGSize(width: 540, height: 1500)).map { $0.label + $0.value }
        #expect(texts.contains { $0.contains("Nothing needs you") } && texts.contains("Optional") && texts.contains("Allow Camera"), "\(texts)")
        #expect(!texts.contains { $0.contains("Everything works") || $0.contains("need you") })
    }

    @Test func aLoginItemThatWaitsNeedsThePersonUntilMacOSAgrees() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        var answer = LoginItem.Status.needsApproval
        let login = LoginItem(.init { answer } set: { _ in }), access = WelcomeAccess { _ in .granted } request: { _ in }
        let texts = AccessibilityTree.read(Form { GeneralSettings(services: services, navigation: SettingsNavigation(), access: access, login: login) }.formStyle(.grouped), size: CGSize(width: 540, height: 1500)).map { $0.label + $0.value }
        #expect(texts.contains { $0.contains("1 thing needs you") } && texts.filter { $0 == "Open System Settings for Login Items" }.count == 2, "\(texts)")
        let status = JPYStatus(services: services, access: access, login: login)
        #expect(status.items == [.loginBlocked])
        answer = .on
        status.refresh()
        #expect(status.items.isEmpty && login.status == .on)
    }

    @Test func theKeysNeedEveryApp() {
        var values = values([.windows])
        #expect(WelcomeAccess.isEnough(.chosenApps, for: values) && !WelcomeAccess.isEnough(.nothing, for: values))
        values.replacesSystemAlerts = true
        #expect(!WelcomeAccess.isEnough(.chosenApps, for: values) && WelcomeAccess.isEnough(.everyApp, for: values))
    }

    @Test func copiesWithoutAPlaceInTheNotchStillMatter() {
        var values = values()
        #expect(JPYStatus.items(for: values, status: { _ in .granted }, isClipboardBlocked: true).needed == [.copiesBlocked], "The shortcut keeps it running")
        (values.clipboardShortcut, values.clipboardOptions.pasteNextShortcut) = (nil, nil)
        #expect(JPYStatus.items(for: values, status: { _ in .granted }, isClipboardBlocked: true).needed.isEmpty)
    }

    @Test func tasksFromElsewhereDoNotNeedReminders() {
        #expect(JPYStatus.items(for: values([.tasks]), status: { _ in .denied }, hasOtherTasks: true).needed.isEmpty)
        #expect(JPYStatus.items(for: values([.tasks]), status: { _ in .denied }).needed == [.permission(.reminders, .denied)])
    }

    @Test func aTokenThatIsRefusedIsNotFine() {
        #expect(JPYStatus.items(for: values([.tasks]), status: { _ in .granted }, refused: [.todoist]).needed == [.refused(.todoist)])
    }

    /// Somebody turns a permission off in System Settings while this page is open beside it.
    @Test func itNoticesWhatIsTakenAwayAndStopsLookingOnceClosed() async throws {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values = values([.windows])
        var answer = WelcomePermission.Status.granted, looks = 0
        let page = Form { GeneralSettings(services: services, navigation: SettingsNavigation(), access: WelcomeAccess { _ in looks += 1; return answer } request: { _ in }) }
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 540, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: page.formStyle(.grouped))
        window.contentView?.layoutSubtreeIfNeeded()
        AccessibilityTree.wake()
        func says(_ text: String) -> Bool {
            RunLoop.main.run(until: .now)
            return AccessibilityTree.items(in: window.contentView!).contains { $0.label.contains(text) || $0.value.contains(text) }
        }
        try await eventually("all is fine") { says("Everything works") }
        answer = .denied
        try await eventually("it notices") { says("1 thing needs you") }
        // As the Settings window does when it closes.
        window.contentView = nil
        try await Task.sleep(for: .milliseconds(100))
        let before = looks
        try await Task.sleep(for: .seconds(1.6))
        #expect(looks == before)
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

    /// The files so far took the space that putting the old ones back would need.
    @Test func aDiskThatFillsUpHalfwayLosesNothing() throws {
        for number in 2...33 { try write(String(repeating: "\(number)", count: 50_000), "notes/note-\(number).txt", in: mac) }
        try write("tiny", "note.txt", in: mac)
        let backup = try AppBackup(folder: mac, defaults: MemoryDefaults()), disk = try TinyDisk(), folder = disk.folder.appending(path: "jpy"), defaults = MemoryDefaults()
        let mine = String(repeating: "mine ", count: 120_000)
        defaults.stored = ["preferences": Data("old".utf8)]
        try write(mine, "note.txt", in: folder)
        try write("two", "notes/note-2.txt", in: folder)
        #expect(throws: (any Error).self) { try backup.restore(to: folder, defaults: defaults) }
        #expect(read("note.txt", in: folder) == mine && read("notes/note-2.txt", in: folder) == "two" && contents(folder.appending(path: "notes")) == ["note-2.txt"])
        #expect(defaults.data(forKey: "preferences") == Data("old".utf8))
        #expect(contents(folder).filter { $0.hasPrefix(".") }.isEmpty)
    }

    /// Saved, taken to a new Mac, and refused there would be the worst moment to find out.
    @Test func whatCouldNotBeOpenedAgainIsNotSaved() throws {
        try write(String(repeating: "0123456789", count: 5_100_000), "note.txt", in: mac)
        let backup = try AppBackup(folder: mac, defaults: MemoryDefaults())
        #expect(throws: AppBackup.Failure.tooLarge) { try backup.data }
    }

    @Test func aClosedNotesFolderIsNotTakenForAnEmptyOne() throws {
        try write("two", "notes/note-2.txt", in: mac)
        let notes = mac.appending(path: "notes").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: notes)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: notes) }
        #expect(throws: AppBackup.Failure.unreadable("notes")) { try AppBackup(folder: self.mac, defaults: MemoryDefaults()) }
    }

    @Test func theFileIsNamedAfterTheDayHere() throws {
        let morning = Calendar.current.startOfDay(for: .now)
        for hour in [0.5, 23.5] {
            let date = morning + hour * 3600, day = Calendar(identifier: .gregorian).dateComponents([.day], from: date).day!
            let document = try BackupDocument(AppBackup(folder: mac, defaults: MemoryDefaults(), now: date))
            #expect(document.fileName.hasSuffix(String(format: "-%02d", day)), "\(document.fileName)")
        }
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

    /// Both lie in jpy's folder, and somebody may count on them.
    @MainActor @Test(arguments: [false, true]) func theQuestionBeforeErasingNamesBackupsAndFeedback(usesLimitScript: Bool) {
        let words = DataSettings.eraseWarning(usesLimitScript: usesLimitScript)
        #expect(words.contains("backups jpy made before restoring") && words.contains("feedback drafts"))
        #expect(words.contains("Copy undo") == usesLimitScript)
    }
}
