import AppKit
import Foundation
import os
import Testing
@testable import JPYKit

/// Notes in a folder that other programs write to as well.
@MainActor @Suite final class NoteFolderTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "jpy-vault-\(UUID().uuidString)")
    private var own: URL { root.appending(path: "own") }
    private var vault: URL { root.appending(path: "Vault") }
    private var bin: URL { root.appending(path: "Trash") }
    private let preferences = Preferences(defaults: nil)

    init() throws {
        for folder in ["own", "Vault", "Trash"] { try FileManager.default.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true) }
        preferences.values.notesOptions.folder = root.appending(path: "Vault").path
    }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appending(path: "Vault").path)
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Helpers

    private func write(_ text: String, _ name: String, daysAgo: Double = 0) throws {
        let file = vault.appending(path: name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -daysAgo * 86_400)], ofItemAtPath: file.path)
    }

    private func read(_ name: String) -> String? { (try? Data(contentsOf: vault.appending(path: name))).map { String(decoding: $0, as: UTF8.self) } }
    private var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: vault.path)) ?? []).sorted() }

    private func model(debounce: Duration = .seconds(60)) -> NotesModel {
        let bin = bin
        return NotesModel(directory: own, debounce: debounce, notificationCenter: NotificationCenter(), preferences: preferences,
                          trash: { try FileManager.default.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) })
    }

    /// On screen, with the folder listed.
    private func opened(debounce: Duration = .seconds(60)) async throws -> NotesModel {
        let model = model(debounce: debounce)
        model.start()
        model.setVisible(true)
        try await eventually("lists the folder") { model.isListed && model.listing == nil }
        return model
    }

    private func look(_ model: NotesModel) async throws {
        model.look(sorts: true)
        try await eventually("looks again") { model.listing == nil }
    }

    // MARK: The list

    @Test func listsOnlyTheNotesDirectlyInTheFolderNewestFirst() async throws {
        try write("b", "Older.md", daysAgo: 2)
        try write("a", "Newer.txt", daysAgo: 1)
        try write("c", "Inside/Deep.md")
        for name in [".hidden.md", "picture.png", "note"] { try write("x", name) }
        try FileManager.default.createDirectory(at: vault.appending(path: "Folder.md"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: vault.appending(path: "Link.md"), withDestinationURL: vault.appending(path: "Older.md"))
        let model = try await opened()
        #expect(model.notes.map(\.title) == ["Newer", "Older"] && model.text == "a")
        #expect(model.notes[1].text.isEmpty, "Read once it is opened")
        model.select(model.notes[1].id)
        #expect(model.text == "b" && model.cursor == 1)
        model.stop()
        #expect(read("Older.md") == "b" && read("Newer.txt") == "a")
    }

    @Test func aVaultWithThousandsShowsTheLatest() throws {
        for index in 0..<230 { try write("\(index)", "Note \(index).md", daysAgo: Double(index)) }
        let listed = try NoteFolder(url: vault).list()
        #expect(listed.count == NoteFolder.limit && listed.first?.name == "Note 0" && listed.last?.name == "Note 199")
    }

    @Test func nothingIsReadBeforeNotesIsOnScreen() throws {
        try write("a", "A.md")
        let model = model()
        model.start()
        #expect(!model.isListed && model.listing == nil && model.isWaiting)
        model.stop()
    }

    @Test func aFolderThatIsNotThereSaysSoAndIsNotMade() async throws {
        try FileManager.default.removeItem(at: vault)
        let model = model()
        model.start()
        model.setVisible(true)
        try await eventually("says so") { model.folderFailure != nil }
        #expect(!model.append("milk"), "The tile shows why")
        try await eventually("tries again") { model.listing == nil }
        #expect(!FileManager.default.fileExists(atPath: vault.path))
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        model.retryLoad()
        try await eventually("opens it") { model.isListed }
        #expect(model.folderFailure == nil && model.text == "milk", "What was added in the meantime is not lost")
        model.stop()
    }

    // MARK: Names

    @Test func aNewNoteIsNamedAfterItsFirstLineOnceYouLeaveIt() async throws {
        try write("x", "Plan.md", daysAgo: 1)
        let model = try await opened()
        model.add()
        model.text = "Pl"
        model.flush()
        #expect(files == ["Pl.md", "Plan.md"], "Saved at once, whatever it is called")
        model.text = "# Plan\nfor May"
        model.setVisible(false)
        #expect(files == ["Plan 2.md", "Plan.md"] && read("Plan 2.md") == "# Plan\nfor May" && read("Plan.md") == "x")
        model.setVisible(true)
        model.text = "# Plan B\nfor May"
        model.add()
        #expect(files == ["Plan B.md", "Plan.md"])
        // From here on others may link to it.
        model.select(model.notes.first { $0.title == "Plan B" }!.id)
        model.text = "Something else"
        model.stop()
        #expect(files == ["Plan B.md", "Plan.md"] && read("Plan B.md") == "Something else")
    }

    @Test func aNoteThatStaysBlankLeavesNoFile() async throws {
        let model = try await opened()
        model.text = "x"
        model.flush()
        #expect(files == ["x.md"])
        model.text = ""
        model.stop()
        #expect(files.isEmpty)
    }

    @Test(arguments: [("../../etc/passwd", "-..-etc-passwd"), ("Plan: a/b", "Plan- a-b"), (".hidden", "hidden"), ("What? #1 [draft]", "What 1 draft"), ("a\u{202E}b\u{0}c\nd", "abcd"),
                      ("  two   spaces ", "two spaces"), ("???", "Note"), ("👨‍👩‍👧 Family", "👨‍👩‍👧 Family"), ("...", "Note")])
    func namesAreSafe(text: String, name: String) { #expect(NoteName.file(text) == name) }

    @Test func aVeryLongNameStillFits() throws {
        let name = NoteName.file(String(repeating: "会議", count: 200))
        #expect(name.utf8.count <= 220)
        #expect(try NoteFolder(url: vault).create("x", name: name, ending: "md").name == name)
    }

    @Test func newFilesEndAsTheOthersDo() async throws {
        try write("a", "A.txt")
        let model = try await opened()
        model.add()
        model.text = "B"
        model.stop()
        #expect(files == ["A.txt", "B.txt"])
    }

    // MARK: Nobody loses text

    @Test func readsAgainWhatChangedElsewhere() async throws {
        try write("one", "A.md")
        try write("two", "B.md", daysAgo: 1)
        let model = try await opened()
        model.cursor = 2
        try write("one and more", "A.md")
        try write("two and more", "B.md")
        try write("new", "C.md")
        try await look(model)
        #expect(model.text == "one and more" && model.note.title == "A")
        #expect(Set(model.notes.map(\.title)) == ["A", "B", "C"])
        model.select(model.notes.first { $0.title == "B" }!.id)
        #expect(model.text == "two and more")
        model.stop()
        #expect(files == ["A.md", "B.md", "C.md"])
    }

    /// Without a look in between: macOS says so.
    @Test func hearsOfAChangeWhileItIsOnScreen() async throws {
        try write("one", "A.md")
        let model = try await opened()
        try await Task.sleep(for: .milliseconds(300))
        try write("from elsewhere", "A.md")
        try await eventually("hears of it") { model.text == "from elsewhere" }
        try write("another", "B.md")
        try await eventually("hears of a new one") { model.notes.count == 2 }
        model.setVisible(false)
        try write("unseen", "A.md")
        try await Task.sleep(for: .milliseconds(400))
        #expect(model.text == "from elsewhere", "Nobody looks")
        model.setVisible(true)
        #expect(model.text == "unseen")
        model.stop()
    }

    @Test func aLookThatIsStillRunningEndsWhenNotesIsHidden() async throws {
        try write("one", "A.md")
        let model = try await opened()
        model.look(sorts: false)
        model.setVisible(false)
        try write("unseen", "A.md")
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.text == "one", "Nobody looks")
        model.setVisible(true)
        #expect(model.text == "unseen")
        model.stop()
    }

    @Test func twoSidesThatChangedAreBothKept() async throws {
        try write("start", "A.md")
        let model = try await opened()
        model.text = "mine"
        try write("theirs", "A.md")
        try await look(model)
        #expect(model.text == "mine", "What is being written stays")
        model.flush()
        #expect(read("A.md") == "theirs" && read("A 2.md") == "mine" && model.keptBoth)
        #expect(model.text == "mine" && model.notes.map(\.title) == ["A 2", "A"])
        model.text = "mine, longer"
        model.flush()
        #expect(files == ["A 2.md", "A.md"] && read("A 2.md") == "mine, longer", "Once")
        model.select(model.notes[1].id)
        #expect(model.text == "theirs" && !model.keptBoth)
        model.stop()
    }

    @Test func theSameChangeOnBothSidesIsNone() async throws {
        try write("start", "A.md")
        let model = try await opened()
        model.text = "same"
        try write("same", "A.md")
        model.flush()
        #expect(files == ["A.md"] && !model.keptBoth && model.saveError == nil)
        model.stop()
    }

    @Test func whatWasDeletedElsewhereGoesAndWhatWasBeingWrittenStays() async throws {
        try write("one", "A.md")
        try write("two", "B.md", daysAgo: 1)
        let model = try await opened()
        model.text = "one, changed"
        for name in files { try FileManager.default.removeItem(at: vault.appending(path: name)) }
        try await look(model)
        #expect(model.notes.map(\.title) == ["A"])
        model.stop()
        #expect(files == ["A.md"] && read("A.md") == "one, changed")
    }

    @Test func followsANoteThatGotAnotherName() async throws {
        try write("one", "A.md")
        let model = try await opened(), id = model.selectedID
        try FileManager.default.moveItem(at: vault.appending(path: "A.md"), to: vault.appending(path: "Renamed.md"))
        try await look(model)
        #expect(model.selectedID == id && model.note.title == "Renamed" && model.notes.count == 1)
        model.text = "two"
        model.stop()
        #expect(files == ["Renamed.md"] && read("Renamed.md") == "two")
    }

    @Test func aNoteRenamedWhileYouTypeKeepsItsNewName() async throws {
        try write("milk", "Plan.md")
        let model = try await opened()
        model.text = "milk\neggs"
        try FileManager.default.moveItem(at: vault.appending(path: "Plan.md"), to: vault.appending(path: "Shopping.md"))
        model.flush()
        #expect(files == ["Shopping.md"] && read("Shopping.md") == "milk\neggs")
        try await look(model)
        #expect(model.notes.count == 1 && model.note.title == "Shopping")
        model.stop()
    }

    @Test func aNameInOtherLettersIsTheSameNote() async throws {
        try write("milk", "Plan.md")
        let model = try await opened()
        model.open(heading: "plan")
        #expect(model.notes.count == 1 && model.text == "milk")
        try await look(model)
        #expect(model.notes.count == 1)
        model.stop()
    }

    @Test func lineEndingsAndFrontMatterStay() async throws {
        let text = "---\r\ntags: [work]\r\ncreated: 2026-03-10\r\n---\r\n\r\n- [ ] milk\r\n"
        try write(text, "Windows.md")
        try write("\u{FEFF}a\nb\r\nc", "Mixed.md", daysAgo: 1)
        let model = try await opened()
        model.text += "- [ ] eggs\n"
        model.flush()
        #expect(read("Windows.md") == text + "- [ ] eggs\r\n" && !model.note.needsSaving)
        model.select(model.notes[1].id)
        model.text += "\nd"
        model.stop()
        #expect(read("Mixed.md").map { Array($0.utf8) } == Array("\u{FEFF}a\nb\r\nc\nd".utf8))
    }

    @Test func aSavedFileKeepsItsDateAndTags() async throws {
        try write("one", "A.md")
        let file = vault.appending(path: "A.md"), made = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.creationDate: made, .posixPermissions: 0o640], ofItemAtPath: file.path)
        #expect(setxattr(file.path, "com.example.tag", "red", 3, 0, 0) == 0)
        let model = try await opened()
        model.text = "two"
        model.stop()
        let now = try FileManager.default.attributesOfItem(atPath: file.path)
        #expect(now[.creationDate] as? Date == made && now[.posixPermissions] as? Int == 0o640 && getxattr(file.path, "com.example.tag", nil, 0, 0, 0) == 3)
        #expect(read("A.md") == "two")
    }

    @Test func filesThatAreNoNotesAreLeftAlone() async throws {
        let picture = Data([0xFF, 0xD8, 0x00, 0x01]), huge = Data(count: Int(NoteFolder.sizeLimit) + 1)
        try picture.write(to: vault.appending(path: "Picture.md"))
        try huge.write(to: vault.appending(path: "Huge.md"))
        try write("secret", "Locked.md")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: vault.appending(path: "Locked.md").path)
        let model = try await opened()
        #expect(model.notes.count == 3)
        for note in model.notes {
            model.select(note.id)
            #expect(model.isUnreadable, "\(note.title)")
            model.clear()
            model.text = "over it"
            model.flush()
        }
        model.stop()
        #expect(files == ["Huge.md", "Locked.md", "Picture.md"])
        #expect(try Data(contentsOf: vault.appending(path: "Picture.md")) == picture && Data(contentsOf: vault.appending(path: "Huge.md")) == huge)
    }

    /// Listed as a file, a link by the time it is saved.
    @Test func aFileThatBecameALinkIsNotFollowed() async throws {
        try write("start", "A.md")
        let model = try await opened(), other = root.appending(path: "elsewhere.txt")
        try Data("elsewhere".utf8).write(to: other)
        model.text = "mine"
        try FileManager.default.removeItem(at: vault.appending(path: "A.md"))
        try FileManager.default.createSymbolicLink(at: vault.appending(path: "A.md"), withDestinationURL: other)
        model.stop()
        #expect(try String(contentsOf: other, encoding: .utf8) == "elsewhere")
        #expect(read("A 2.md") == "mine")
    }

    /// A drive that was pulled out, and jpy quits before it is back.
    @Test func textNoFolderTookIsThereTheNextTime() async throws {
        try write("start", "A.md")
        let first = try await opened(), away = root.appending(path: "Away")
        try FileManager.default.moveItem(at: vault, to: away)
        first.text = "written on the train"
        first.flush()
        #expect(first.saveError != nil && first.text == "written on the train")
        try await look(first)
        #expect(first.text == "written on the train" && first.folderFailure == nil, "It stays in sight")
        first.stop()
        #expect(!FileManager.default.fileExists(atPath: vault.path), "No folder in place of the drive")

        try FileManager.default.moveItem(at: away, to: vault)
        let next = try await opened()
        #expect(next.text == "written on the train" && next.saveError == nil)
        next.stop()
        #expect(read("A.md") == "start" && read("written on the train.md") == "written on the train")
        let last = try await opened()
        #expect(last.notes.count == 2, "Once")
        last.stop()
    }

    @Test func whatSearchAddedWhileTheFolderWasAwayIsThereTheNextTime() async throws {
        let away = root.appending(path: "Away")
        try FileManager.default.moveItem(at: vault, to: away)
        let first = model()
        first.start()
        #expect(!first.append("buy milk"), "The tile shows why")
        try await eventually("looks for the folder") { first.folderFailure != nil }
        first.stop()

        try FileManager.default.moveItem(at: away, to: vault)
        let next = try await opened()
        #expect(next.notes.contains { $0.text == "buy milk" })
        next.stop()
    }

    @Test func aDeletedNoteGoesToTheTrashAndComesBack() async throws {
        try write("one", "A.md")
        try write("two", "Daily/B.md")
        let model = try await opened()
        model.clear()
        #expect(files == ["Daily"] && FileManager.default.fileExists(atPath: bin.appending(path: "A.md").path))
        #expect(model.notes.count == 1 && model.text.isEmpty && model.canUndoClear)
        model.undoClear()
        model.flush()
        #expect(read("A.md") == "one" && model.notes.map(\.title) == ["A"])
        model.open(vault.appending(path: "Daily/B.md"), at: 0)
        model.clear()
        model.undoClear()
        model.stop()
        #expect(read("Daily/B.md") == "two", "Back in its folder")
    }

    @Test func theTrashHasTheLastWordsToo() async throws {
        try write("one", "A.md")
        let model = try await opened()
        model.text = "one and the last words"
        model.clear()
        #expect(try String(contentsOf: bin.appending(path: "A.md"), encoding: .utf8) == "one and the last words")
        #expect(files == [])
        model.undoClear()
        #expect(model.text == "one and the last words")
        model.stop()
    }

    @Test func deletingYourWordsLeavesThoseOfSomebodyElse() async throws {
        try write("one", "A.md")
        let model = try await opened()
        model.text = "mine"
        try write("theirs", "A.md")
        model.clear()
        #expect(read("A.md") == "theirs" && files == ["A.md"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: bin.path).count == 1)
        model.stop()
    }

    @Test func aNoteTheTrashDoesNotTakeStays() async throws {
        try write("one", "A.md")
        let model = NotesModel(directory: own, notificationCenter: NotificationCenter(), preferences: preferences, trash: { _ in throw CocoaError(.featureUnsupported) })
        model.start()
        model.setVisible(true)
        try await eventually("lists") { model.isListed }
        model.clear()
        #expect(model.text == "one" && model.saveError != nil && files == ["A.md"])
        model.stop()
    }

    @Test func theCursorStaysAtItsWords() {
        #expect(PlainTextEditor.place(of: 5, in: "milk\neggs", after: "bread\nmilk\neggs") == 11)
        #expect(PlainTextEditor.place(of: 5, in: "milk\neggs", after: "milk\neggs\ntea") == 5)
        #expect(PlainTextEditor.place(of: 9, in: "milk\neggs", after: "tea") == 3 && PlainTextEditor.place(of: 4, in: "", after: "") == 0)
    }

    @Test func aSavedPlaceBeforeTheStartOpensAtTheStart() async throws {
        try write("Milk", "A.md")
        let model = try await opened()
        model.setVisible(false)
        model.stop()
        let place = try #require(FileManager.default.enumerator(at: own, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL }.first { $0.lastPathComponent == "last-file.json" })
        let saved = try String(contentsOf: place, encoding: .utf8)
        #expect(saved.contains(#""cursor" : 0"#))
        try Data(saved.replacing(#""cursor" : 0"#, with: #""cursor" : -5"#).utf8).write(to: place)
        let next = try await opened()
        #expect(next.text == "Milk" && next.cursor == 0)
        next.stop()
    }

    // MARK: Another folder

    @Test func choosingAFolderCopiesAndMovesNothing() async throws {
        preferences.values.notesOptions.folder = nil
        try Data("Groceries\n- [ ] milk".utf8).write(to: own.appending(path: "note.txt"))
        let model = model()
        model.start()
        model.add()
        model.text = "Ideas: a/b"
        let notes = model.present()
        #expect(notes.map(\.text) == ["Groceries\n- [ ] milk", "Ideas: a/b"])
        try write("Groceries of somebody else", "Groceries.md")
        #expect(model.move(to: vault.path, copying: notes) == 0)
        model.setVisible(true)
        try await eventually("lists") { model.isListed }
        #expect(files == ["Groceries 2.md", "Groceries.md", "Ideas- a-b.md"] && read("Groceries 2.md") == "Groceries\n- [ ] milk")
        #expect(try String(contentsOf: own.appending(path: "note.txt"), encoding: .utf8) == "Groceries\n- [ ] milk")
        #expect(FileManager.default.fileExists(atPath: own.appending(path: "notes/note-2.txt").path))

        // And back. What is there already is not copied twice.
        #expect(model.move(to: nil, copying: model.present()) == 0)
        #expect(Set(model.notes.map(\.text)) == ["Groceries\n- [ ] milk", "Ideas: a/b", "Groceries\nGroceries of somebody else", "Groceries 2\nGroceries\n- [ ] milk", "Ideas- a-b\nIdeas: a/b"]
            || Set(model.notes.map(\.text)).isSuperset(of: ["Groceries\n- [ ] milk", "Ideas: a/b"]))
        #expect(files.count == 3)
        model.stop()
    }

    @Test func copiesThatDoNotFitAreCounted() throws {
        let model = model()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: vault.path)
        #expect(model.move(to: vault.path, copying: [(nil, "a"), ("B", "b")]) == 2)
        #expect(files.isEmpty)
    }

    @Test func anotherSetupKeepsTheFolder() {
        preferences.values.notesOptions.dailyName = "[Day] D"
        preferences.values.addSetup(named: "Work")
        preferences.values.addSetup(named: "Travel")
        preferences.values.switchTo(preferences.values.setups[0].id)
        #expect(preferences.values.notesOptions.folder == vault.path && preferences.values.notesOptions.dailyName == "[Day] D")
    }

    // MARK: The note of the day and of an event

    @Test(arguments: [("YYYY-MM-DD", "2026-12-31"), ("", "2026-12-31"), ("Daily/YYYY-MM-DD", "Daily/2026-12-31"), ("dddd, D MMMM YYYY", "Thursday, 31 December 2026"), ("[Week] WW GGGG", "Week 53 2026"),
                      ("DD.MM.YY", "31.12.26"), ("../[..]/YYYY", "Note/Note/2026"), ("YYYY/MM/DD ddd", "2026/12/31 Thu"), ("[Day]", "Day"), ("MMMM Do, YYYY", "December 31st, 2026"), ("YYYYMMDD", "20261231"), ("///", "2026-12-31")])
    func namesADayAsObsidianDoes(format: String, name: String) {
        let day = Date(timeIntervalSince1970: 1_798_718_400) // 31 December 2026, noon in Greenwich
        #expect(NoteName.daily(format, on: day, locale: Locale(identifier: "en_GB"), zone: .gmt) == name)
    }

    @Test func todaysNoteIsOpenedOrStarted() async throws {
        let today = NoteName.daily(NoteName.daily, on: .now)
        let model = model()
        model.start()
        // Before anything is listed, as from a shortcut.
        model.openToday()
        try await eventually("lists") { model.isListed }
        #expect(model.note.title == today && model.text.isEmpty && files.isEmpty, "No file before the first word")
        model.openToday()
        #expect(model.notes.filter { $0.title == today }.count == 1)
        model.text = "Call Sam"
        model.stop()
        #expect(files == ["\(today).md"] && read("\(today).md") == "Call Sam", "Not named after its first line")

        // One that Obsidian made, in its own folder.
        preferences.values.notesOptions.dailyName = "Daily/YYYY-MM-DD"
        try write("From Obsidian", "Daily/\(today).md")
        let next = try await opened()
        next.openToday()
        #expect(next.text == "From Obsidian")
        try FileManager.default.removeItem(at: vault.appending(path: "Daily"))
        try await look(next)
        next.openToday()
        next.text = "Mine"
        next.stop()
        #expect(read("Daily/\(today).md") == "Mine")
    }

    @Test func todaysNoteIsNotWrittenThroughALink() async throws {
        let elsewhere = root.appending(path: "Elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: vault.appending(path: "Daily"), withDestinationURL: elsewhere)
        preferences.values.notesOptions.dailyName = "Daily/YYYY-MM-DD"
        let model = try await opened()
        model.openToday()
        model.text = "x"
        model.flush()
        #expect(model.saveError != nil && model.text == "x")
        #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
    }

    @Test func todaysNoteInJpysOwnFolderStartsWithTheDate() {
        preferences.values.notesOptions.folder = nil
        let model = model(), today = NoteName.daily(NoteName.daily, on: .now)
        model.start()
        model.text = "Groceries"
        model.openToday()
        #expect(model.text == "\(today)\n" && model.notes.count == 2)
        model.select(1)
        model.openToday()
        #expect(model.notes.count == 2 && model.text == "\(today)\n")
    }

    @Test func anEventFindsItsNoteAgain() async throws {
        let heading = "Standup: Q1/Q2, 10 March 2026, 15:00"
        let model = model()
        model.start()
        model.open(heading: heading)
        try await eventually("lists") { model.isListed }
        #expect(model.text == heading + "\n" && model.cursor == (heading as NSString).length + 1)
        model.text += "Ask Ana"
        model.stop()
        #expect(files == ["Standup- Q1-Q2, 10 March 2026, 15-00.md"])
        // So old that it is not in the list any more, and with another first line.
        try write("---\ntags: x\n---\nAsk Ana", files[0], daysAgo: 400)
        for index in 0..<NoteFolder.limit { try write("x", "Other \(index).md") }
        let next = try await opened()
        #expect(!next.notes.contains { $0.title.hasPrefix("Standup") })
        next.open(heading: heading)
        #expect(next.text.hasSuffix("Ask Ana") && files.count == NoteFolder.limit + 1)
        try await look(next)
        #expect(next.text.hasSuffix("Ask Ana"), "It stays open")
        next.stop()
    }

    @Test func whatSearchAddsGoesToTheFileAsItIsNow() async throws {
        try write("milk", "A.md")
        let model = try await opened()
        model.setVisible(false)
        try write("milk\neggs", "A.md")
        #expect(model.append("tea"))
        #expect(read("A.md") == "milk\neggs\ntea" && files == ["A.md"])
        model.stop()
    }

    // MARK: Search

    @Test func searchFindsWordsTitleFirst() async throws {
        try write("Bring lemons", "Shopping.md")
        try write("nothing", "Lemon cake.md", daysAgo: 3)
        try write("---\ntags: fruit\n---\n" + String(repeating: "word ", count: 60) + "then Lemonade at the end\nnext", "Long.md", daysAgo: 1)
        try write("melons", "Other.md")
        try Data([0xFF, 0x00]).write(to: vault.appending(path: "Broken.md"))
        let pages = NoteSearch.pages(in: NoteFolder(url: vault))
        let hits = NoteSearch.hits(for: ["lemon"], in: pages)
        #expect(hits.map(\.title) == ["Lemon cake", "Shopping", "Long"] && hits[0].line.isEmpty && hits[1].line == "Bring lemons")
        #expect(hits[2].line.hasPrefix("…") && hits[2].line.contains("Lemonade") && hits[2].line.count < 150)
        #expect(NoteSearch.hits(for: ["cake", "nothing"], in: pages).map(\.title) == ["Lemon cake"], "Some words in the title, some in the text")
        #expect(NoteSearch.hits(for: ["lemon", "zebra"], in: pages).isEmpty)

        let model = model()
        model.start()
        model.open(hits[2].url, at: hits[2].place)
        try await eventually("opens it") { model.note.title == "Long" && model.loadState == .loaded }
        #expect((model.text as NSString).substring(from: model.cursor).hasPrefix("Lemonade"))
        model.stop()
    }

    @Test func searchWaitsForWords() {
        #expect(NoteSearch.words("le") == nil && NoteSearch.words(":heart") == nil && NoteSearch.words("12 * 30") == nil && NoteSearch.words("  ") == nil)
        #expect(NoteSearch.words("lem on") == ["lem", "on"] && NoteSearch.words("会議") == ["会議"])
        let page = NoteSearch.Page(url: vault, title: "x", text: "今日の会議")
        #expect(NoteSearch.hits(for: ["会議"], in: [page]).first?.line == "今日の会議")
    }

    @Test func searchReadsOnceAVisitAndOnlyWhenAskedTo() async throws {
        let notes = QuickNotes(), reads = OSAllocatedUnfairLock(initialState: 0), page = NoteSearch.Page(url: vault, title: "Groceries", text: "Lemons")
        notes.load = { reads.withLock { $0 += 1 }; return [page] }
        var found = 0
        notes.find(NoteSearch.words("le")) { found += 1 }
        #expect(reads.withLock { $0 } == 0)
        for query in ["lem", "lemo", "lemons"] { notes.find(NoteSearch.words(query)) { found += 1 } }
        try await eventually("finds it") { notes.hits(for: "lemons").map(\.title) == ["Groceries"] }
        #expect(reads.withLock { $0 } == 1 && found == 1)
        #expect(notes.hits(for: "lemon").count == 1 && notes.hits(for: "lemur").isEmpty, "The last hits stay only while they fit")
        notes.close()
        #expect(notes.hits(for: "lemons").isEmpty)
    }

    @Test func returnInSearchOpensTheNote() async throws {
        let quick = QuickModel(preferences: preferences, folder: own), page = NoteSearch.Page(url: vault.appending(path: "Groceries.md"), title: "Groceries", text: "Oat milk\nLemons")
        var opened: [NoteHit] = []
        quick.notes.load = { [page] }
        quick.notes.open = { opened.append($0) }
        quick.query = "lemons"
        try await eventually("finds the note") { quick.items.contains { $0.title == "Groceries" } }
        let item = try #require(quick.items.first { $0.title == "Groceries" })
        #expect(item.detail == "Lemons" && item.primaryTitle(pastes: true) == "Open")
        quick.run(item, paster: Paster(preferences: preferences) {})
        #expect(opened.map(\.place) == [9] && !quick.hasUsage, "What was looked for in notes is not remembered")
        quick.options.setShown(.notes, false)
        quick.query = "lemon"
        #expect(!quick.items.contains { $0.title == "Groceries" })
    }
}
