import AppKit
import Foundation
import Testing
@testable import JPYKit

@MainActor @Suite final class NotesTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-notes-\(UUID().uuidString)")
    private let pasteboard = NSPasteboard.withUniqueName()
    private let center = NotificationCenter()

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    // MARK: After an update

    /// The files as jpy 0.1 left them. Nobody asked for another folder, so not one byte moves.
    @Test func whatWasThereBeforeTheUpdateIsThereAfterIt() throws {
        let old = ["note.txt": "Groceries\r\n- [ ] milk\r\n", "notes/note-2.txt": "Standup, 10 March 2026\nAsk Ana", "notes/note-7.txt": "---\ntags: work\n---\nIdeas",
                   "notes/last.json": #"{"note":2,"cursor":7}"#]
        try FileManager.default.createDirectory(at: folder.appending(path: "notes"), withIntermediateDirectories: true)
        for (name, text) in old { try Data(text.utf8).write(to: folder.appending(path: name)) }
        func dates() throws -> [String: Date] {
            try old.keys.filter { $0.hasSuffix("txt") }.reduce(into: [:]) { $0[$1] = try FileManager.default.attributesOfItem(atPath: folder.appending(path: $1).path)[.modificationDate] as? Date }
        }
        let before = try dates()

        let preferences = Preferences(defaults: nil)
        preferences.values = Preferences.decode(Data(#"{"notesOptions":{"textSize":"large","counter":"characters","checksSpelling":true}}"#.utf8))
        let model = NotesModel(directory: folder, notificationCenter: center, preferences: preferences)
        model.start()
        model.setVisible(true)
        #expect(model.notes.map(\.text) == ["note.txt", "notes/note-2.txt", "notes/note-7.txt"].map { old[$0]! })
        #expect(model.selectedID == 2 && model.cursor == 7 && model.options.textSize == .large)
        model.notes.map(\.id).forEach(model.select)
        model.setVisible(false)
        model.stop()

        #expect(try dates() == before)
        for (name, text) in old where name.hasSuffix("txt") { #expect(try Data(contentsOf: folder.appending(path: name)) == Data(text.utf8), "\(name)") }
        #expect(Set(try FileManager.default.subpathsOfDirectory(atPath: folder.path)) == Set(old.keys).union(["notes"]))
    }

    @Test func countsWordsQuietly() {
        #expect(NoteStats.wordCount("") == 0)
        #expect(NoteStats.wordCount("   \n\t  ") == 0)
        #expect(NoteStats.wordCount("hello") == 1)
        #expect(NoteStats.wordCount("hello   world\nnext line") == 4)
        #expect(NoteStats.wordCount("Title\n- item one\n- item two") == 5)
        #expect(NoteStats.wordCountLabel(0) == "0 words")
        #expect(NoteStats.wordCountLabel(1) == "1 word")
        #expect(NoteStats.wordCountLabel(3) == "3 words")
    }

    @Test func savesAndReloadsAtomicallyCreatingDirectory() throws {
        let nested = folder.appending(path: "nested/support/jpy", directoryHint: .isDirectory)
        let model = NotesModel(directory: nested, debounce: .milliseconds(30), notificationCenter: center)
        model.start()
        #expect(model.loadState == .loaded)
        #expect(model.text.isEmpty)

        model.text = "First line\nSecond line"
        model.flush()
        let saved = try String(contentsOf: nested.appending(path: "note.txt"), encoding: .utf8)
        #expect(saved == "First line\nSecond line")

        let relaunched = NotesModel(directory: nested, notificationCenter: center)
        relaunched.start()
        #expect(relaunched.text == "First line\nSecond line")
    }

    @Test func aSavedPlaceBeforeTheStartOpensAtTheStart() throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "notes"), withIntermediateDirectories: true)
        try Data("Milk".utf8).write(to: folder.appending(path: "note.txt"))
        try Data(#"{"note":1,"cursor":-5}"#.utf8).write(to: folder.appending(path: "notes/last.json"))
        let model = NotesModel(directory: folder, notificationCenter: center)
        model.start()
        #expect(model.cursor == 0)
    }

    @Test func aHeadingOpensItsNoteAgain() {
        let model = NotesModel(directory: folder, notificationCenter: center)
        model.start()
        model.text = "Groceries"
        model.open(heading: "Design review, 11 March")
        #expect(model.notes.count == 2 && model.text == "Design review, 11 March\n" && model.cursor == 24)
        model.text += "- [ ] Ask about tiles"
        model.select(1)
        model.open(heading: "Design review, 11 March")
        #expect(model.notes.count == 2 && model.text.hasSuffix("tiles"))
        model.open(heading: "Design review, 18 March")
        #expect(model.notes.count == 3 && model.notes[0].text == "Groceries")
    }

    @Test func debouncesAutosave() async throws {
        let model = NotesModel(directory: folder, debounce: .milliseconds(80), notificationCenter: center)
        model.start()
        model.text = "a"
        model.text = "ab"
        model.text = "abc"
        #expect(model.hasPendingSave)
        #expect(!FileManager.default.fileExists(atPath: model.fileURL.path))

        try await eventually("saves after the pause") { !model.hasPendingSave }
        let saved = try String(contentsOf: model.fileURL, encoding: .utf8)
        #expect(saved == "abc")
        #expect(!model.hasPendingSave)
    }

    @Test func flushesOnStopAndAppTermination() throws {
        let model = NotesModel(directory: folder, debounce: .seconds(60), notificationCenter: center)
        model.start()
        model.text = "saved on terminate"
        center.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(try String(contentsOf: model.fileURL, encoding: .utf8) == "saved on terminate")

        model.text = "saved on stop"
        model.stop()
        #expect(try String(contentsOf: model.fileURL, encoding: .utf8) == "saved on stop")

        // After stop, termination observer is detached so no extra work fires.
        model.text = "after stop"
        center.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(try String(contentsOf: model.fileURL, encoding: .utf8) == "saved on stop")
    }

    @Test func neverOverwritesUnreadableFileAndRecoversOnRetry() throws {
        let noteURL = folder.appending(path: "note.txt")
        let invalidUTF8 = Data([0xFF, 0xFE, 0xFD, 0x80])
        try invalidUTF8.write(to: noteURL)

        let model = NotesModel(directory: folder, debounce: .milliseconds(20), notificationCenter: center)
        model.start()
        #expect(model.isUnreadable)

        model.text = "must not clobber"
        model.flush()
        model.stop()
        let preserved = try Data(contentsOf: noteURL)
        #expect(preserved == invalidUTF8)

        // Once the file is readable again, retryLoad recovers cleanly.
        try Data("recovered text".utf8).write(to: noteURL)
        model.retryLoad()
        #expect(model.loadState == .loaded)
        #expect(model.text == "recovered text")
    }

    /// jpy shows the file in Finder, and somebody adds to it in another app while jpy is open.
    @Test func whatAnotherAppWroteIsNotWrittenOver() throws {
        let model = NotesModel(directory: folder, debounce: .seconds(60), notificationCenter: center)
        model.start()
        model.text = "mine"
        model.flush()
        try Data("mine, and more".utf8).write(to: model.fileURL)
        model.text = "mine, changed"
        model.flush()
        #expect(model.text == "mine, changed" && model.notes.map(\.text) == ["mine, changed", "mine, and more"])
        #expect(model.notes.count == 2, "Once")
        model.flush()

        // Removing a note keeps what jpy never showed as well.
        try Data("mine, and more words".utf8).write(to: folder.appending(path: "note.txt"))
        model.clear()
        let next = NotesModel(directory: folder, notificationCenter: center)
        next.start()
        #expect(next.notes.map(\.text) == ["mine, and more", "mine, and more words"])

        // No text at all, so it stays and jpy says why nothing is saved.
        let rich = Data([0xFF, 0xFE, 0x00, 0xD8])
        try rich.write(to: next.fileURL)
        next.text = "new"
        next.flush()
        #expect(try Data(contentsOf: next.fileURL) == rich && next.saveError != nil)
    }

    @Test func treatsDirectoryAtNotePathAsUnreadable() throws {
        let noteURL = folder.appending(path: "note.txt", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: noteURL, withIntermediateDirectories: true)

        let model = NotesModel(directory: folder, notificationCenter: center)
        model.start()
        #expect(model.isUnreadable)
        model.text = "do not replace directory"
        model.flush()
        var isDir: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: noteURL.path, isDirectory: &isDir))
        #expect(isDir.boolValue)
    }

    @Test func demoModeNeverWritesToDisk() async throws {
        let demoDir = folder.appending(path: "demo-never-created", directoryHint: .isDirectory)
        let model = NotesModel(directory: demoDir, debounce: .milliseconds(20), notificationCenter: center)
        model.loadDemo()
        #expect(!model.text.isEmpty)
        model.text = "edited in demo"
        model.flush()
        model.stop()
        try await Task.sleep(for: .milliseconds(60))
        #expect(!FileManager.default.fileExists(atPath: demoDir.path))
    }

    @Test func clearSupportsUndoUntilNewTyping() {
        let model = NotesModel(directory: folder, debounce: .seconds(60), notificationCenter: center)
        model.start()
        model.text = "important draft"
        model.clear()
        #expect(model.text.isEmpty)
        #expect(model.canUndoClear)

        model.undoClear()
        #expect(model.text == "important draft")
        #expect(!model.canUndoClear)

        model.clear()
        model.text = "brand new note"
        #expect(!model.canUndoClear)
        model.undoClear()
        #expect(model.text == "brand new note")
    }

    @Test func copyAllMarksPasteboardAsOwnWrite() {
        let model = NotesModel(directory: folder, notificationCenter: center)
        model.text = "copy me"
        model.copyAll(to: pasteboard)
        #expect(pasteboard.string(forType: .string) == "copy me")
        #expect(pasteboard.types?.contains(Paster.ownType) == true)
        #expect(model.justCopied)
    }

    @Test func focusHoldsAlwaysBalance() {
        let model = NotesModel(directory: folder, notificationCenter: center)
        let state = NotchState()
        model.setFocused(true, state: state)
        model.setFocused(true, state: state)
        #expect(state.holds == 1)
        model.setFocused(false, state: state)
        model.setFocused(false, state: state)
        #expect(state.holds == 0)
    }

    @Test func theOldNoteBecomesTheFirstOfMany() throws {
        try Data("written before".utf8).write(to: folder.appending(path: "note.txt"))
        let model = NotesModel(directory: folder, notificationCenter: center)
        model.start()
        #expect(model.notes.count == 1 && model.text == "written before")

        model.add()
        model.text = "second"
        model.add()
        model.text = "third"
        model.select(2)
        model.cursor = 3
        model.stop()
        #expect(try String(contentsOf: folder.appending(path: "note.txt"), encoding: .utf8) == "written before")

        let relaunched = NotesModel(directory: folder, notificationCenter: center)
        relaunched.start()
        #expect(relaunched.notes.map(\.text) == ["written before", "second", "third"])
        #expect(relaunched.text == "second" && relaunched.cursor == 3)
    }

    @Test func aDeletedNoteCanComeBack() throws {
        let model = NotesModel(directory: folder, notificationCenter: center)
        model.start()
        model.text = "one"
        model.add()
        model.add()
        #expect(model.notes.count == 2, "a blank note is reused")
        model.text = "two"
        model.select(1)
        model.clear()
        #expect(model.notes.map(\.text) == ["two"] && model.text == "two")
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "note.txt").path))
        model.undoClear()
        model.flush()
        #expect(model.notes.map(\.text) == ["one", "two"] && model.text == "one")
        #expect(try String(contentsOf: folder.appending(path: "note.txt"), encoding: .utf8) == "one")
    }

    @Test func oneUnreadableNoteLeavesTheOthersUsable() throws {
        try Data([0xFF, 0xFE, 0x80]).write(to: folder.appending(path: "note.txt"))
        try FileManager.default.createDirectory(at: folder.appending(path: "notes"), withIntermediateDirectories: true)
        try Data("fine".utf8).write(to: folder.appending(path: "notes/note-2.txt"))
        let model = NotesModel(directory: folder, notificationCenter: center)
        model.start()
        #expect(model.isUnreadable)
        model.clear()
        #expect(model.notes.count == 2)
        model.select(2)
        #expect(model.text == "fine")
    }

    @Test func readsChecklists() {
        let text = "List\n- [ ] milk\n  - [x] eggs\n- [] no\n- plain"
        let items = NoteChecklist.items(in: text)
        #expect(items.map(\.isDone) == [false, true])
        #expect((text as NSString).substring(with: items[1].mark) == "- [x]")
        #expect((text as NSString).substring(with: items[1].words) == "eggs")
        #expect(NoteChecklist.items(in: "a - [ ] no\n- [ ]\n- [ ]no\n\t- [X] 👍 yes\r\n- [ ] ").map(\.words.length) == [6, 0])
        #expect(NoteChecklist.items(in: "- [").isEmpty && NoteChecklist.items(in: "- [ ] a - [x] b").count == 1)
    }

    @Test func returnContinuesLists() {
        #expect(NoteChecklist.continuation(at: 10, in: "- [x] milk") == .insert("\n- [ ] "))
        #expect(NoteChecklist.continuation(at: 8, in: "  - eggs") == .insert("\n  - "))
        #expect(NoteChecklist.continuation(at: 6, in: "- [ ] ") == .end(NSRange(location: 0, length: 6)))
        #expect(NoteChecklist.continuation(at: 4, in: "text") == nil)
        #expect(NoteChecklist.continuation(at: 0, in: "- eggs") == nil)
    }

    @Test func tickingChangesOnlyThePlainText() throws {
        let view = NoteTextView.make()
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        view.string = "- [ ] milk"
        view.styleChecklists()
        view.setSelectedRange(NSRange(location: 10, length: 0))
        view.insertNewline(nil)
        #expect(view.string == "- [ ] milk\n- [ ] ")
        view.insertNewline(nil)
        #expect(view.string == "- [ ] milk\n")
    }

    // MARK: Lists and sums

    @Test func linesBecomeAChecklistAndBack() {
        let list = "- [ ] Milk\n\n  - [ ] Oats\n- [ ] 2 lemons\n- [x] Tea"
        #expect(NoteChecklist.toggled("• Milk\n\n  - Oats\n1. 2 lemons\n- [x] Tea") == list)
        #expect(NoteChecklist.toggled(list) == "Milk\n\n  Oats\n2 lemons\nTea")
        #expect(NoteChecklist.toggled("") == "- [ ] " && NoteChecklist.toggled("3.5 kg") == "- [ ] 3.5 kg")
    }

    @Test func aListPastedIntoAnItemBecomesItems() {
        #expect(NoteChecklist.pasted("Milk\n- Oats\n\n- [x] Tea\n", at: 6, in: "- [ ] ") == "Milk\n- [ ] Oats\n- [x] Tea")
        #expect(NoteChecklist.pasted("Milk\nOats", at: 0, in: "") == nil && NoteChecklist.pasted("Milk", at: 6, in: "- [ ] ") == nil)
    }

    @Test(arguments: [("12 * 3 =", "36"), ("12*3= ", "36"), ("- [ ] Rent $1,200 + $80 =", "1,280"), ("Seats - 4 * 12 =", "48"), ("tax 5 x 3 =", "15"),
                      ("Change -4 + 10 =", "6"), ("(2 + 3) * 4 =", "20"), ("200 + 10% =", "220")])
    func answersLinesThatEndInEquals(_ line: String, _ answer: String) {
        #expect(NoteSum.answer(to: line, locale: Locale(identifier: "en_US")) == answer)
    }

    @Test(arguments: ["12 * 3", "a =", "=", "x = 4", "12 =", "4 / 0 =", "12 * 3 = 36", "let x ="]) func leavesOtherLinesAlone(_ line: String) {
        #expect(NoteSum.answer(to: line, locale: Locale(identifier: "en_US")) == nil)
    }

    /// A wrong answer is worse than none, as Return writes it down.
    @Test(arguments: ["4 nights * 120 + 80 =", "100 euros - 4 * 12 =", "4 nights x 120 + 80 =", "1e5 + 3 =", "v2 + 3 =", "1:30 + 2 =", "abc1+79="])
    func answersOnlyWhatItReadsWhole(_ line: String) {
        #expect(NoteSum.answer(to: line, locale: Locale(identifier: "en_US")) == nil)
    }

    @Test func undoTakesBackOnlyTheAnswer() {
        final class Undo: NSObject, NSTextViewDelegate {
            let manager = UndoManager()
            func undoManager(for view: NSTextView) -> UndoManager? { manager }
        }
        let view = NoteTextView.make(), undo = Undo()
        view.allowsUndo = true
        view.delegate = undo
        // Every key is an event of its own.
        undo.manager.groupsByEvent = false
        func press(_ key: () -> Void) {
            undo.manager.beginUndoGrouping()
            key()
            undo.manager.endUndoGrouping()
        }
        for character in "12 * 3 =" { press { view.insertText(String(character), replacementRange: view.selectedRange()) } }
        view.styleChecklists()
        press { view.insertNewline(nil) }
        #expect(view.string == "12 * 3 = 36\n")
        undo.manager.undo()
        #expect(view.string == "12 * 3 =")
    }

    @Test func windowsLineEndsStayLines() {
        #expect(NoteChecklist.toggled("Milk\r\n\r\nOats") == "- [ ] Milk\r\n\r\n- [ ] Oats")
        #expect(NoteChecklist.toggled("- [ ] Milk\r\n\r\n- [x] Oats") == "Milk\r\n\r\nOats")
        #expect(NoteChecklist.items(in: "- [ ] Milk\r\n- [x] Oats").map(\.words.length) == [4, 4])
    }

    @Test func returnAndTabKeepTheAnswer() {
        let view = NoteTextView.make()
        func type(_ text: String) {
            view.string = text
            view.styleChecklists()
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        type("12 * 3 =")
        #expect(view.string == "12 * 3 =", "Nothing is written until somebody asks")
        view.insertTab(nil)
        #expect(view.string == "12 * 3 = 36")
        type("- [ ] 12 * 3 =")
        view.insertNewline(nil)
        #expect(view.string == "- [ ] 12 * 3 = 36\n- [ ] ")
        type("Milk\nOats\nTea")
        view.setSelectedRange(NSRange(location: 2, length: 5))
        view.toggleChecklist()
        #expect(view.string == "- [ ] Milk\n- [ ] Oats\nTea")
        view.toggleChecklist()
        #expect(view.string == "Milk\nOats\nTea")
        view.setSelectedRange(NSRange(location: 0, length: 5))
        view.toggleChecklist()
        #expect(view.string == "- [ ] Milk\nOats\nTea", "The line after the selection is left alone")
    }

    @Test func titlesAndFileNames() {
        #expect(Note(id: 1, text: "\n- [ ] Call Mina\nmore").title == "Call Mina")
        #expect(Note(id: 1, text: "  ").title == "Empty note")
        #expect(Note(id: 1, text: "Plan: a/b").fileName == "Plan- a-b.txt")
    }

    @Test func optionsApplyAtOnce() {
        let preferences = Preferences(defaults: nil)
        let model = NotesModel(directory: folder, notificationCenter: center, preferences: preferences)
        model.text = "four words in here"
        #expect(model.counterText == "4 words")
        preferences.values.notesOptions.counter = .characters
        #expect(model.counterText == "18 characters")
        preferences.values.notesOptions.counter = .nothing
        #expect(model.counterText == nil)
        model.stepTextSize(by: -1)
        #expect(preferences.values.notesOptions.textSize == .standard)
        model.stepTextSize(by: 5)
        #expect(preferences.values.notesOptions.textSize == .larger)
    }
}
