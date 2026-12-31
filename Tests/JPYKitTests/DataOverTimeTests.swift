import AppKit
import Testing
@testable import JPYKit

/// Every file that is written whole. Each can save something old and something new, and say what it reads.
enum WholeFile: CaseIterable {
    case note, countdowns, scripts, shelf, unsentTasks, snippets

    var name: String {
        switch self {
        case .note: "note.txt"
        case .countdowns: "countdowns.json"
        case .scripts: "scripts.json"
        case .shelf: "shelf.json"
        case .unsentTasks: "unsent-tasks.json"
        case .snippets: "snippets.json"
        }
    }

    /// True when the file counts as empty from here on, so the next save writes. False when it is refused and nothing is written.
    func readsBlank(in folder: URL) -> Bool {
        switch self {
        case .note: NoteStore(directory: folder).load(1) == .missing
        case .countdowns: CountdownStore(directory: folder).load() == .items([])
        case .scripts: (try? ScriptStore(directory: folder).load()) != nil
        case .shelf: ShelfStore(folder: folder).load().isEmpty
        case .unsentTasks: JSONFile<UnsentTasks>(url: folder.appending(path: name)).load() ?? UnsentTasks() == UnsentTasks()
        case .snippets: JSONFile<[Snippet]>(url: folder.appending(path: name)).load() == nil
        }
    }

    func save(_ text: String, in folder: URL) throws {
        switch self {
        case .note: try NoteStore(directory: folder).save(text, id: 1)
        case .countdowns: try CountdownStore(directory: folder).save([CountdownItem(title: text, day: WallDay(.now, in: .gmt), added: WallDay(.now, in: .gmt))])
        case .scripts: try ScriptStore(directory: folder).save(ScriptLibrary(PrompterScript(text: text)))
        case .shelf: try ShelfStore(folder: folder).save([ShelfItem(content: .text(text))])
        case .unsentTasks: try JSONFile(url: folder.appending(path: name)).save(UnsentTasks(entry: text))
        case .snippets: try JSONFile(url: folder.appending(path: name)).save([Snippet(name: text, keyword: "", text: text)])
        }
    }
}

private func contents(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

/// What stays of someone's data when the disk, the file, the clock or the Mac is not what it was.
@MainActor @Suite final class DataOverTimeTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-time-\(UUID().uuidString)")

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Files written whole

    @Test func aFullDiskKeepsTheLastGoodFile() throws {
        let disk = try TinyDisk()
        for file in WholeFile.allCases { try file.save("old", in: disk.folder) }
        let before = try WholeFile.allCases.map { try Data(contentsOf: disk.folder.appending(path: $0.name)) }
        try disk.fill()
        for file in WholeFile.allCases {
            #expect(throws: (any Error).self, "\(file) says it could not save") { try file.save(String(repeating: "new", count: 10_000), in: disk.folder) }
        }
        #expect(try WholeFile.allCases.map { try Data(contentsOf: disk.folder.appending(path: $0.name)) } == before)
        #expect(contents(disk.folder).filter { !$0.hasPrefix(".") } == (WholeFile.allCases.map(\.name) + ["filler"]).sorted(), "nothing half written stays")
    }

    @Test(arguments: WholeFile.allCases) func aLockedFolderKeepsTheLastGoodFile(_ file: WholeFile) throws {
        try file.save("old", in: folder)
        let before = try Data(contentsOf: folder.appending(path: file.name))
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        #expect(throws: (any Error).self) { try file.save("new", in: folder) }
        #expect(try Data(contentsOf: folder.appending(path: file.name)) == before)
    }

    /// A save makes a new file and swaps it in, so a crash leaves the old one or the new one. A second name for the old file shows that nobody wrote into it.
    @Test(arguments: WholeFile.allCases) func aCrashWhileSavingLeavesAWholeFile(_ file: WholeFile) throws {
        try file.save("old", in: folder)
        let url = folder.appending(path: file.name), witness = folder.appending(path: "witness")
        let before = try Data(contentsOf: url)
        try FileManager.default.linkItem(at: url, to: witness)
        try file.save("new", in: folder)
        #expect(try Data(contentsOf: witness) == before && Data(contentsOf: url) != before)
    }

    /// Damaged, and in a shape a later jpy might choose. The bytes stay somewhere in the folder, whatever is saved next.
    @Test(arguments: WholeFile.allCases, [Data([0xFF, 0xFE, 0x00]), Data(#"{"version":2,"items":[]}"#.utf8)])
    func whatCannotBeReadIsNeverLost(_ file: WholeFile, bytes: Data) throws {
        if file == .note, bytes.first == UInt8(ascii: "{") { return }
        try bytes.write(to: folder.appending(path: file.name))
        if file.readsBlank(in: folder) { try file.save("new", in: folder) }
        #expect(try contents(folder).contains { try Data(contentsOf: folder.appending(path: $0)) == bytes })
    }

    // MARK: Shelf

    @Test func aShelfThatCannotBeReadIsNotWrittenOver() throws {
        let store = ShelfStore(folder: folder)
        try store.save([ShelfItem(content: .text("old"))])
        let before = try Data(contentsOf: folder.appending(path: "shelf.json"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.appending(path: "shelf.json").path)
        try store.save(store.load() + [ShelfItem(content: .text("new"))])
        for name in contents(folder) { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder.appending(path: name).path) }
        #expect(try contents(folder).contains { try Data(contentsOf: folder.appending(path: $0)) == before })
    }

    @Test func receivedFilesMoveAlongToANewHome() async throws {
        let old = folder.appending(path: "Users/sam/jpy"), new = folder.appending(path: "Users/samantha/jpy")
        let model = ShelfModel(store: ShelfStore(folder: old), inbox: NotificationCenter())
        model.start()
        model.receive(Data("x".utf8), named: "Photo.jpg")
        try FileManager.default.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        // A copy, because a bookmark would follow a move on the same disk.
        try FileManager.default.copyItem(at: old, to: new)
        try FileManager.default.removeItem(at: old)

        let moved = ShelfModel(store: ShelfStore(folder: new), inbox: NotificationCenter())
        moved.start()
        #expect(contents(new.appending(path: "shelf-files")).count == 1, "the only copy of the photo")
        await moved.locateFiles()
        #expect(moved.missing.isEmpty && moved.items.first?.file?.path.hasPrefix(new.path) == true)
    }

    @Test func aShelfThatCouldNotBeSavedIsTriedAgain() throws {
        let model = ShelfModel(store: ShelfStore(folder: folder), inbox: NotificationCenter())
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("note", forType: .string)
        model.setVisible(true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        _ = model.accept(pasteboard)
        #expect(model.saveFailed)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        model.setVisible(false)
        #expect(!model.saveFailed && ShelfStore(folder: folder).load().count == 1)
    }

    // MARK: Countdowns

    @Test func aCountdownAddedEarlyKeepsTheOthers() throws {
        try WholeFile.countdowns.save("old", in: folder)
        let model = CountdownModel(preferences: Preferences(defaults: nil), store: CountdownStore(directory: folder), defaults: nil)
        var draft = CountdownDraft()
        (draft.text, draft.pickedDay) = ("new", WallDay(2030, 1, 2))
        #expect(model.commit(draft))
        #expect(CountdownStore(directory: folder).load().titles == ["old", "new"])
    }

    // MARK: Clipboard

    private func copy(_ id: String, daysAgo: Double = 0, picture: Data? = nil) -> ClipboardEntry {
        var item = ClipboardItem(id: id, kind: picture == nil ? .text : .image, text: picture == nil ? id : "", source: ClipboardSource(bundleID: nil, name: "Editor"),
                                 date: .now.addingTimeInterval(-daysAgo * 86_400))
        if let picture { (item.image, item.bytes) = ("\(id).png", picture.count) }
        return ClipboardEntry(item: item, payload: ClipboardPayload(text: item.text, image: picture))
    }

    private static func noise(_ count: Int) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) }) }

    @Test func copiesWaitUntilTheDiskHasRoom() async throws {
        let disk = try TinyDisk(), picture = Self.noise(300_000), home = disk.folder.appending(path: "clipboard")
        let store = ClipboardStore(folder: home), saving = Saving()
        store.onSaving = saving.note
        store.save([copy("old")])
        #expect(try await store.load().count == 1)

        try disk.fill()
        store.save([copy("new"), copy("picture", picture: picture)])
        store.setPinned(true, group: nil, id: "new")
        store.setPinned(true, group: nil, id: "old")
        store.setName("Name", id: "old")
        store.finish()
        #expect(saving.last == false)

        try disk.makeRoom()
        store.finish()
        #expect(saving.last == true)
        let again = ClipboardStore(folder: home)
        let items = Dictionary(uniqueKeysWithValues: try await again.load().map { ($0.id, $0) })
        #expect(items["old"]?.isPinned == true && items["old"]?.name == "Name")
        #expect(items["new"]?.isPinned == true)
        #expect(try await again.payload(for: #require(items["picture"])).image == picture, "whole, not the part that fitted")
    }

    /// Clearing the history is what people do to make room, and what they do with something private.
    @Test(arguments: [false, true]) func aFullDiskStillDeletes(_ aCopyWaits: Bool) async throws {
        let disk = try TinyDisk(), home = disk.folder.appending(path: "clipboard")
        let store = ClipboardStore(folder: home)
        store.save(["pinned", "secret", "other"].map { copy($0) } + [copy("picture", picture: Self.noise(1000))])
        store.setPinned(true, group: nil, id: "pinned")
        let items = try await store.load()
        try disk.fill()
        if aCopyWaits { store.save([copy("new", picture: Self.noise(300_000))]) }

        store.delete(items.filter { $0.id == "secret" })
        store.finish()
        let file = home.appending(path: "history.sqlite")
        #expect(try SQLiteDatabase(path: file.path).query("SELECT id FROM items ORDER BY id") { $0.text(0) } == ["other", "picture", "pinned"])
        store.clear(keepsPinned: true)
        store.finish()
        #expect(try SQLiteDatabase(path: file.path).query("SELECT id FROM items") { $0.text(0) } == ["pinned"])
        #expect(!contents(home.appending(path: "images")).contains("picture.png"))
        #expect(try !Data(contentsOf: file).contains(Data("secret".utf8)))
    }

    /// The list reads neither index, so this damage shows only when something is written or looked up.
    @Test(arguments: ["byDate", "sqlite_autoindex_items_1"]) func damageTheListDoesNotShowLosesNothing(_ index: String) async throws {
        let first = ClipboardStore(folder: folder), path = folder.appending(path: "history.sqlite")
        let long = ClipboardEntry(item: copy("long").item, payload: ClipboardPayload(text: String(repeating: "long ", count: 1000)))
        first.save((0..<19).map { copy("copy \($0)") } + [long, copy("picture", picture: Self.noise(100))])
        first.finish()
        let page = try #require(try SQLiteDatabase(path: path.path).query("SELECT rootpage FROM sqlite_master WHERE name = ?", [.text(index)]) { $0.int(0) }.first)
        let file = try FileHandle(forWritingTo: path)
        try file.seek(toOffset: UInt64(page - 1) * 4096)
        try file.write(contentsOf: Data(repeating: 0xFF, count: 4096))
        try file.close()

        let store = ClipboardStore(folder: folder), saving = Saving()
        store.onSaving = saving.note
        let items = try await store.load()
        #expect(items.count == 21)
        #expect(try await store.payload(for: #require(items.first { $0.id == "long" })) == long.payload, "not only the part that is shown")
        store.save([copy("after")])
        store.delete(items.filter { $0.id == "copy 3" })
        store.finish()
        #expect(saving.last != false)
        let again = try await ClipboardStore(folder: folder).load().map(\.id)
        #expect(again.count == 21 && again.contains("after") && !again.contains("copy 3"))
        #expect(contents(folder.appending(path: "images")) == ["picture.png"])
    }

    @Test func aPictureCutShortByACrashIsWrittenAgain() async throws {
        let picture = Self.noise(10_000), images = folder.appending(path: "images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try picture.prefix(100).write(to: images.appending(path: "a.png"))
        let store = ClipboardStore(folder: folder), entry = copy("a", picture: picture)
        store.save([entry])
        _ = try await store.load()
        #expect(try Data(contentsOf: images.appending(path: "a.png")) == picture)
    }

    @Test func picturesNobodyKnowsLeave() async throws {
        let images = folder.appending(path: "images"), store = ClipboardStore(folder: folder)
        store.save([copy("a", picture: Self.noise(100))])
        store.finish()
        try Data("left by a crash".utf8).write(to: images.appending(path: "b.png"))
        _ = try await ClipboardStore(folder: folder).load()
        #expect(contents(images) == ["a.png"])
    }

    /// Someone cleans up the big file and leaves the folder of pictures, or a sync tool brings back only part of it.
    @Test func picturesStayWhenOnlyTheHistoryFileIsGone() async throws {
        let images = folder.appending(path: "images"), store = ClipboardStore(folder: folder), picture = Self.noise(100)
        #expect(store.newKeptPictures == 0)
        store.save([copy("a", picture: picture)])
        store.finish()
        try FileManager.default.removeItem(at: folder.appending(path: "history.sqlite"))
        let next = ClipboardStore(folder: folder), kept = next.keptPicturesFolder
        #expect(try await next.load().isEmpty && contents(images).isEmpty)
        #expect(try Data(contentsOf: kept.appending(path: "a.png")) == picture && next.newKeptPictures == 1)
        // Said again until somebody read it, then never.
        #expect(ClipboardStore(folder: folder).newKeptPictures == 1)
        next.noteKeptPictures()
        #expect(ClipboardStore(folder: folder).newKeptPictures == 0 && contents(kept) == ["a.png"])
        // A second time the first ones stay as they are.
        next.save([copy("a", picture: Self.noise(50))])
        next.finish()
        try FileManager.default.removeItem(at: folder.appending(path: "history.sqlite"))
        let third = ClipboardStore(folder: folder)
        _ = try await third.load()
        #expect(contents(kept).count == 3 && third.newKeptPictures == 2, "Two pictures and the mark")
        #expect(try Data(contentsOf: kept.appending(path: "a.png")) == picture)
        third.clear(keepsPinned: true)
        third.finish()
        #expect(contents(folder).contains("kept-pictures"))
        third.clear(keepsPinned: false)
        third.finish()
        #expect(!contents(folder).contains("kept-pictures"))
    }

    @Test func aCrashInTheMiddleOfASaveIsUndone() async throws {
        let store = ClipboardStore(folder: folder)
        store.save((0..<300).map { copy("copy \($0)") })
        _ = try await store.load()
        // Another program changes every row, spills them to disk and dies before the end.
        let sqlite = Process(), input = Pipe(), output = Pipe()
        sqlite.executableURL = URL(filePath: "/usr/bin/sqlite3")
        sqlite.arguments = [folder.appending(path: "history.sqlite").path]
        (sqlite.standardInput, sqlite.standardOutput) = (input, output)
        try sqlite.run()
        try input.fileHandleForWriting.write(contentsOf: Data("PRAGMA cache_size=1; BEGIN; UPDATE items SET text = 'gone' || hex(randomblob(900)); SELECT 'done';\n".utf8))
        #expect(String(decoding: output.fileHandleForReading.availableData, as: UTF8.self).contains("done"))
        kill(sqlite.processIdentifier, SIGKILL)
        sqlite.waitUntilExit()
        #expect(contents(folder).contains("history.sqlite-journal"), "it died in the middle")
        let items = try await ClipboardStore(folder: folder).load()
        #expect(items.count == 300 && items.allSatisfy { $0.text.hasPrefix("copy ") })
    }

    @Test func damageInTheMiddleOfTheHistoryIsSetAside() async throws {
        let first = ClipboardStore(folder: folder)
        first.save((0..<500).map { copy("copy \($0) \(String(repeating: "x", count: 200))") })
        _ = try await first.load()
        first.finish()
        let file = try FileHandle(forWritingTo: folder.appending(path: "history.sqlite"))
        let size = try file.seekToEnd()
        try file.seek(toOffset: 8192)
        try file.write(contentsOf: Data(repeating: 0xFF, count: Int(size) - 8192))
        try file.close()
        let store = ClipboardStore(folder: folder)
        #expect(try await store.load().isEmpty)
        #expect(contents(folder).contains { $0.hasPrefix("unreadable-") })
        store.save([copy("after")])
        #expect(try await store.load().map(\.id) == ["after"])
    }

    @Test func aHistoryFromALaterJpyIsLeftAlone() async throws {
        let store = ClipboardStore(folder: folder), file = folder.appending(path: "history.sqlite")
        store.save([copy("a")])
        store.finish()
        let database = try SQLiteDatabase(path: file.path)
        #expect(try database.query("PRAGMA user_version") { $0.int(0) } == [1])
        try database.run("PRAGMA user_version = 2")
        let before = try Data(contentsOf: file)
        let model = ClipboardModel(preferences: Preferences(defaults: nil), folder: folder, pasteboard: .withUniqueName(), playSound: {})
        model.start()
        await model.loaded()
        #expect(model.status == .tooNew && !model.isWatching)
        model.stop()
        #expect(try Data(contentsOf: file) == before)
        #expect(contents(folder) == ["history.sqlite", "images"])
    }

    @Test func aHistoryFromBeforeVersionsIsRead() async throws {
        let store = ClipboardStore(folder: folder)
        store.save([copy("a")])
        store.finish()
        try SQLiteDatabase(path: folder.appending(path: "history.sqlite").path).run("PRAGMA user_version = 0")
        #expect(try await ClipboardStore(folder: folder).load().map(\.id) == ["a"])
    }

    // MARK: The clock

    @Test func aClockSetAheadDeletesNothing() async throws {
        let store = ClipboardStore(folder: folder)
        store.save([copy("old", daysAgo: 100)])
        store.finish()
        let model = ClipboardModel(preferences: Preferences(defaults: nil), folder: folder, pasteboard: .withUniqueName(), playSound: {})
        // The same as a clock that moved 100 days ahead since the start.
        model.clock.date -= 100 * 86_400
        model.start()
        await model.loaded()
        model.prune()
        #expect(model.items.map(\.id) == ["old"])
        model.clock = ClockCheck()
        model.prune()
        #expect(model.items.isEmpty)
        model.stop()
    }

    @Test func sleepIsNotAWrongClock() {
        let asleep = Duration.seconds(30 * 86_400)
        let check = ClockCheck(date: .now - 30 * 86_400, start: .now - asleep)
        #expect(check.isPlausible(.now))
        #expect(!check.isPlausible(.now + 2 * 86_400) && !check.isPlausible(.now - 2 * 86_400))
    }

    @Test func aShelfThatClearsItselfWaitsForTheRightClock() throws {
        try ShelfStore(folder: folder).save([ShelfItem(content: .text("old"), added: .now - 10 * 86_400)])
        let preferences = Preferences(defaults: nil)
        preferences.values.shelfOptions.clearsAfterDays = 7
        let model = ShelfModel(store: ShelfStore(folder: folder), preferences: preferences, inbox: NotificationCenter())
        model.clock.date -= 10 * 86_400
        model.start()
        #expect(model.items.count == 1)
        model.clock = ClockCheck()
        model.removeExpired()
        #expect(model.items.isEmpty)
    }

    // MARK: Going back to an older jpy

    @Test func anOlderJpyKeepsACopyFirst() throws {
        let newer = try #require(AppVersion("2.0")), older = try #require(AppVersion("1.9"))
        #expect(AppFolder.lastVersion(folder) == nil)
        try WholeFile.countdowns.save("trip", in: folder)
        try NoteStore(directory: folder).save("two", id: 2)
        try FileManager.default.createDirectory(at: folder.appending(path: "clipboard"), withIntermediateDirectories: true)
        for version in [older, newer, newer] { AppFolder.keepBeforeOlder(than: version, in: folder, preferences: nil) }
        #expect(AppFolder.lastVersion(folder) == newer)
        #expect(!contents(folder).contains { $0.hasPrefix("Before") }, "an update needs no copy")

        AppFolder.keepBeforeOlder(than: nil, in: folder, preferences: nil)
        AppFolder.keepBeforeOlder(than: older, in: folder, preferences: Data("{}".utf8))
        let kept = folder.appending(path: "Before going back from 2.0")
        #expect(contents(kept) == ["countdowns.json", "notes", "preferences.json"])
        #expect(CountdownStore(directory: kept).load().titles == ["trip"] && NoteStore(directory: kept).load(2) == .loaded("two"))
        #expect(AppFolder.lastVersion(folder) == older)
        for version in [newer, older] { AppFolder.keepBeforeOlder(than: version, in: folder, preferences: nil) }
        #expect(contents(folder).filter { $0.hasPrefix("Before") }.count == 2, "a second time keeps both")
    }

    @Test func aCopyThatDoesNotFitIsTriedAgain() throws {
        let newer = try #require(AppVersion("2.0")), older = try #require(AppVersion("1.9"))
        try WholeFile.note.save("text", in: folder)
        AppFolder.keepBeforeOlder(than: newer, in: folder, preferences: nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        AppFolder.keepBeforeOlder(than: older, in: folder, preferences: nil)
        #expect(AppFolder.lastVersion(folder) == newer)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        AppFolder.keepBeforeOlder(than: older, in: folder, preferences: nil)
        #expect(contents(folder.appending(path: "Before going back from 2.0")) == ["note.txt"])
    }

    // MARK: A new Mac

    @Test func aMissingKeychainEntryIsNotForgotten() async {
        let defaults = MemoryDefaults()
        defaults.stored["connected"] = ["todoist"]
        let connections = Connections(store: MemorySecretStore(), defaults: defaults)
        #expect(connections.connected == [.todoist] && connections.token(for: .todoist) == nil)
        try? connections.connect(.todoist, token: "t")
        #expect(connections.token(for: .todoist) == "t")
    }

    // MARK: Two copies

    @Test func theLastOfTwoCopiesWinsWhole() throws {
        let one = NotesModel(directory: folder), two = NotesModel(directory: folder)
        (one.start(), two.start())
        (one.text, two.text) = ("one", "two")
        (one.flush(), two.flush())
        #expect(NoteStore(directory: folder).load(1) == .loaded("two"))
    }

    // MARK: Growth

    @Test func habitsInSearchStayFew() {
        var usage = QuickUsage()
        for index in 0..<1000 { usage.record("app:\(index)", query: "q\(index)", at: .now) }
        #expect(usage.entries.count == QuickUsage.limit && usage.picks.count == QuickUsage.limit)
    }

    @Test func twoCopiesOfJpyShareTheHistory() async throws {
        let one = ClipboardStore(folder: folder), two = ClipboardStore(folder: folder)
        for index in 0..<20 {
            one.save([copy("one \(index)")])
            two.save([copy("two \(index)")])
        }
        (one.finish(), two.finish())
        #expect(try await one.load().count == 40)
    }
}

private final class Saving: @unchecked Sendable {
    private let lock = NSLock()
    private var works: Bool?
    var last: Bool? { lock.withLock { works } }
    @Sendable func note(_ works: Bool) { lock.withLock { self.works = works } }
}

private extension CountdownStore.Loaded {
    var titles: [String] { if case .items(let items) = self { items.map(\.title) } else { [] } }
}
