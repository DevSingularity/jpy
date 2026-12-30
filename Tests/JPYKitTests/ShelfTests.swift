import AppKit
import AVFoundation
import Testing
import UniformTypeIdentifiers
@testable import JPYKit

@MainActor @Suite final class ShelfTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-shelf-\(UUID().uuidString)")
    private let pasteboard = NSPasteboard.withUniqueName()
    private let inbox = NotificationCenter()
    private var store: ShelfStore { ShelfStore(folder: folder.appending(path: "store")) }

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = folder.appending(path: name)
        try Data(name.utf8).write(to: url)
        return url
    }

    private func drop(_ objects: [any NSPasteboardWriting], on model: ShelfModel) -> Bool {
        pasteboard.clearContents()
        pasteboard.writeObjects(objects)
        return model.accept(pasteboard)
    }

    @Test func acceptsSeveralFilesInOrder() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        let files = [try makeFile("a.txt"), try makeFile("b c.txt")]
        #expect(drop(files.map { $0 as NSURL }, on: model))
        #expect(model.items.map(\.name) == ["a.txt", "b c.txt"])
    }

    @Test func acceptsLinksAndText() {
        let model = ShelfModel(store: store, inbox: inbox)
        #expect(drop([NSURL(string: "https://example.com/a")!], on: model))
        #expect(drop(["https://example.com/b" as NSString], on: model))
        #expect(drop(["see https://example.com/c" as NSString], on: model))
        #expect(model.items.map(\.content) == [
            .text("see https://example.com/c"),
            .link(ShelfLink(url: URL(string: "https://example.com/b")!)),
            .link(ShelfLink(url: URL(string: "https://example.com/a")!)),
        ])
    }

    @Test func keepsTheTitleABrowserSends() {
        let item = NSPasteboardItem()
        item.setString("https://example.com/", forType: .URL)
        item.setString("Example page", forType: .init("public.url-name"))
        let model = ShelfModel(store: store, inbox: inbox)
        #expect(drop([item], on: model))
        #expect(model.items.first?.content == .link(ShelfLink(url: URL(string: "https://example.com/")!, title: "Example page")))
    }

    @Test func refusesNothingUseful() {
        let model = ShelfModel(store: store, inbox: inbox)
        #expect(!drop(["  \n" as NSString], on: model))
        #expect(!drop([folder.appending(path: "never-existed") as NSURL], on: model))
        #expect(model.items.isEmpty)
    }

    @Test func droppingAgainMovesToTheFront() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        let a = try makeFile("a.txt"), b = try makeFile("b.txt")
        _ = drop([a as NSURL, b as NSURL], on: model)
        let id = model.items[1].id
        #expect(drop([b as NSURL, b as NSURL], on: model))
        #expect(model.items.map(\.name) == ["b.txt", "a.txt"])
        #expect(model.items[0].id == id)
    }

    @Test func survivesRelaunch() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        _ = drop([try makeFile("a.txt") as NSURL, "note" as NSString, NSURL(string: "https://example.com")!], on: model)
        let relaunched = ShelfModel(store: store, inbox: inbox)
        relaunched.start()
        #expect(relaunched.items.count == 3)
        #expect(relaunched.items == model.items)
    }

    @Test func unreadableStoreIsSetAside() throws {
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data("nope".utf8).write(to: store.folder.appending(path: "shelf.json"))
        #expect(store.load().isEmpty)
        try Data("nope again".utf8).write(to: store.folder.appending(path: "shelf.json"))
        #expect(store.load().isEmpty)
        let kept = try FileManager.default.contentsOfDirectory(atPath: store.folder.path)
        #expect(kept.count == 2 && kept.allSatisfy { $0.hasPrefix("shelf-unreadable-") })
    }

    @Test func followsAMovedFileAfterRelaunch() async throws {
        let file = try makeFile("a.txt")
        _ = drop([file as NSURL], on: ShelfModel(store: store, inbox: inbox))
        try FileManager.default.moveItem(at: file, to: folder.appending(path: "renamed.txt"))
        let model = ShelfModel(store: store, inbox: inbox)
        model.start()
        await model.locateFiles()
        #expect(model.items.first?.name == "renamed.txt")
        #expect(model.missing.isEmpty)
    }

    @Test func marksMissingFilesAndRecovers() async throws {
        let model = ShelfModel(store: store, inbox: inbox)
        let file = try makeFile("a.txt")
        _ = drop([file as NSURL, "note" as NSString], on: model)
        let id = model.items[0].id
        try FileManager.default.removeItem(at: file)
        await model.locateFiles()
        #expect(model.missing == [id])
        #expect(model.usable.count == 1)

        _ = try makeFile("a.txt")
        await model.locateFiles()
        #expect(model.missing.isEmpty)
    }

    @Test func removingLeavesTheFileAlone() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        let file = try makeFile("a.txt")
        _ = drop([file as NSURL], on: model)
        model.selectAll()
        model.actions.removeSelection()
        #expect(model.items.isEmpty && model.selection.isEmpty)
        #expect(store.load().isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func clearingCanBeUndone() {
        let model = ShelfModel(store: store, inbox: inbox)
        _ = drop(["one" as NSString, "two" as NSString], on: model)
        let before = model.items
        model.clear()
        #expect(model.items.isEmpty && store.load().isEmpty)
        model.undoRemove()
        #expect(model.items == before && store.load() == before)

        model.clear()
        _ = drop(["three" as NSString], on: model)
        model.undoRemove()
        #expect(model.items.count == 3, "What came in later stays")
    }

    @Test func undoGoesBackStepByStep() {
        let model = ShelfModel(store: store, inbox: inbox)
        _ = drop(["one" as NSString, "two" as NSString, "three" as NSString], on: model)
        let before = model.items
        for item in before.prefix(2) { model.remove([item.id]) }
        model.undoRemove()
        #expect(model.items == Array(before.dropFirst()))
        model.undoRemove()
        #expect(model.items == before && model.undoable == nil)
        model.undoRemove()
        #expect(model.items == before)
    }

    @Test func demoNeverWrites() {
        let model = ShelfModel(store: store, inbox: inbox)
        model.loadDemo()
        #expect(drop(["note" as NSString], on: model))
        #expect(!FileManager.default.fileExists(atPath: store.folder.path))
    }

    // MARK: Shelves and options from before

    /// Exactly what the first version wrote.
    private func writeOldShelf(_ texts: [String]) throws {
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let items = texts.map { "{\"id\":\"\(UUID().uuidString)\",\"content\":{\"text\":{\"_0\":\"\($0)\"}}}" }
        try Data("[\(items.joined(separator: ","))]".utf8).write(to: store.folder.appending(path: "shelf.json"))
    }

    @Test func loadsAShelfWithoutDates() throws {
        try writeOldShelf(["one", "two"])
        let preferences = Preferences(defaults: nil)
        preferences.values.shelfOptions.clearsAfterDays = 1
        let model = ShelfModel(store: store, preferences: preferences, inbox: inbox)
        model.start()
        #expect(model.items.map(\.content) == [.text("one"), .text("two")])
        #expect(model.items.allSatisfy { $0.added != nil })
    }

    @Test func aDropBeforeTheFirstOpeningKeepsWhatWasThere() throws {
        try writeOldShelf(["old"])
        #expect(drop(["new" as NSString], on: ShelfModel(store: store, inbox: inbox)))
        #expect(store.load().map(\.content) == [.text("new"), .text("old")])
    }

    @Test func oldOptionsKeepTheirValues() throws {
        let defaults = MemoryDefaults()
        defaults.set(Data(#"{"shelfOptions":{"clearsAfterDays":7},"mirrorOptions":{"zoom":2}}"#.utf8), forKey: "preferences")
        let values = Preferences(defaults: defaults).values
        #expect(values.shelfOptions.clearsAfterDays == 7 && values.shelfOptions.keepsAfterDragOut)
        #expect(values.shelfOptions.dropActions == ShelfDropAction.allCases)
        #expect(values.mirrorOptions.zoom == 2 && values.mirrorOptions.isFlipped)
    }

    @Test func oldItemsLeaveAfterTheChosenTime() {
        let now = Date.now
        let items = [0.5, 2, 8].map { ShelfItem(content: .text("\($0)"), added: now.addingTimeInterval(-$0 * 86_400)) } + [ShelfItem(content: .text("undated"))]
        #expect(items.expired(afterDays: 0, now: now).isEmpty)
        #expect(items.expired(afterDays: 1, now: now) == [items[1].id, items[2].id])
        #expect(items.expired(afterDays: 7, now: now) == [items[2].id])
    }

    // MARK: Files of our own

    private struct FakePromise: ShelfPromise {
        var name: String?
        func deliver(to folder: URL, done: @escaping @Sendable (Result<URL, any Error>) -> Void) -> Int {
            DispatchQueue.global().async {
                guard let name else { return done(.failure(CocoaError(.fileWriteUnknown))) }
                let url = folder.appending(path: name)
                try? Data(name.utf8).write(to: url)
                done(.success(url))
            }
            return 1
        }
    }

    private var received: [String] { (try? FileManager.default.contentsOfDirectory(atPath: store.received.url.path)) ?? [] }

    @Test func promisedFilesLiveWithTheShelfAndLeaveWithIt() async throws {
        let model = ShelfModel(store: store, inbox: inbox)
        model.start()
        model.setVisible(true)
        let own = try makeFile("own.txt")
        _ = drop([own as NSURL], on: model)
        model.receive([FakePromise(name: "photo.jpg"), FakePromise(name: "photo.jpg"), FakePromise()])
        #expect(model.arriving == 3)
        try await eventually("promises settle") { model.arriving == 0 }
        #expect(model.items.map(\.name).sorted() == ["own.txt", "photo.jpg", "photo.jpg"])
        #expect(model.notice == .missed(1))
        let photo = try #require(model.items.first { $0.name == "photo.jpg" }?.file?.path)
        #expect(FileManager.default.fileExists(atPath: photo))

        model.clear()
        #expect(FileManager.default.fileExists(atPath: photo), "undo still needs it")
        #expect(model.undoSavesFiles)
        model.undoRemove()
        #expect(model.items.count == 3)
        model.clear()
        model.setVisible(false)
        #expect(received.isEmpty)
        #expect(FileManager.default.fileExists(atPath: own.path))
    }

    @Test func receivedFilesSurviveARelaunchAndAnUnreadableList() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        ShelfInbox.send(Data("x".utf8), named: "Photo.jpg", through: inbox)
        #expect(model.items.map(\.name) == ["Photo.jpg"])
        ShelfModel(store: store, inbox: NotificationCenter()).start()
        #expect(received.count == 1)

        try Data("nope".utf8).write(to: store.folder.appending(path: "shelf.json"))
        ShelfModel(store: store, inbox: NotificationCenter()).start()
        #expect(received.count == 1, "the list set aside may still name it")
    }

    // MARK: Files the list does not name

    /// A start after this one, with whatever is on disk by now.
    private func nextStart() -> ShelfModel {
        let model = ShelfModel(store: store, inbox: NotificationCenter())
        model.start()
        model.setVisible(true)
        model.setVisible(false)
        return model
    }

    private func names(_ model: ShelfModel) -> [String] { model.items.map(\.name).sorted() }

    @Test(arguments: ["missing", "damaged", "newer", "locked at quit"]) func aReceivedFileComesBackWithoutItsList(list: String) throws {
        let model = ShelfModel(store: store, inbox: inbox), file = store.folder.appending(path: "shelf.json")
        model.start()
        _ = drop(["words" as NSString], on: model)
        model.receive(Data("a".utf8), named: "First.jpg")
        func setMode(_ mode: Int) throws { try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: store.folder.path) }
        defer { try? setMode(0o700) }
        if list == "locked at quit" { try setMode(0o500) }
        model.receive(Data("b".utf8), named: "Second.jpg")
        inbox.post(name: NSApplication.willTerminateNotification, object: nil)
        try setMode(0o700)
        switch list {
        case "missing": try FileManager.default.removeItem(at: file)
        case "damaged": try Data("[{".utf8).write(to: file)
        case "newer":
            // A later jpy knows one more kind of item.
            let known = try JSONEncoder().encode([ShelfItem(content: .text("words"))])
            try Data(String(decoding: known, as: UTF8.self).replacing("[", with: #"[{"id":"\#(UUID())","content":{"song":{"_0":"la"}}},"#, maxReplacements: 1).utf8).write(to: file)
        default: break
        }
        let before = try? Data(contentsOf: file), next = nextStart()
        let keepsText = ["newer", "locked at quit"].contains(list)
        #expect(names(next) == ["First.jpg", "Second.jpg"] + (keepsText ? ["Text"] : []) && received.count == 2)
        #expect(names(nextStart()) == names(next), "Once, and saved")
        if list == "newer" || list == "damaged" {
            let kept = try FileManager.default.contentsOfDirectory(at: store.folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("shelf-unreadable-") }
            #expect(kept.count == 1)
            #expect(try kept.first.map { try Data(contentsOf: $0) } == before)
        }
    }

    /// The disk is full from the moment the file came until after jpy quit.
    @Test func aFullDiskAtQuitLosesNoReceivedFile() throws {
        let disk = try TinyDisk(), store = ShelfStore(folder: disk.folder.appending(path: "jpy"))
        let model = ShelfModel(store: store, inbox: inbox)
        model.start()
        model.receive(Data("a".utf8), named: "First.jpg")
        _ = drop([String(repeating: "long ", count: 40_000) as NSString], on: model)
        try #require(!model.saveFailed)
        // Room for the file, but not for the list with the long text.
        try disk.fill()
        try disk.makeRoom(bytes: 60_000)
        model.receive(Data("b".utf8), named: "Second.jpg")
        inbox.post(name: NSApplication.willTerminateNotification, object: nil)
        try #require(model.saveFailed && model.items.count == 3)
        for hasRoom in [false, true] {
            if hasRoom { try disk.makeRoom() }
            let next = ShelfModel(store: store, inbox: NotificationCenter())
            next.start()
            next.setVisible(true)
            next.setVisible(false)
            #expect(names(next) == ["First.jpg", "Second.jpg", "Text"] && next.saveFailed == !hasRoom)
        }
    }

    @Test func whatThePersonRemovedStaysGone() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        model.start()
        for name in ["Gone.jpg", "Back.jpg", "Kept.jpg"] { model.receive(Data("x".utf8), named: name) }
        // Quits while Undo is still there, and the list is lost as well.
        model.remove(Set(model.items.filter { $0.name == "Back.jpg" }.map(\.id)))
        model.undoRemove()
        model.remove(Set(model.items.filter { $0.name == "Gone.jpg" }.map(\.id)))
        #expect(received.count == 3)
        try FileManager.default.removeItem(at: store.folder.appending(path: "shelf.json"))
        #expect(names(nextStart()) == ["Back.jpg", "Kept.jpg"] && received.count == 2)
    }

    /// Writes some files of a drag and never says that the last one is done.
    private struct StuckPromise: ShelfPromise {
        var whole: [String]
        func deliver(to folder: URL, done: @escaping @Sendable (Result<URL, any Error>) -> Void) -> Int {
            for name in whole {
                let url = folder.appending(path: name)
                try? Data(name.utf8).write(to: url)
                done(.success(url))
            }
            try? Data("ha".utf8).write(to: folder.appending(path: "Half.mov"))
            return whole.count + 1
        }
    }

    @Test func onlyAHalfFinishedCopyIsClearedAfterACrash() async throws {
        let model = ShelfModel(store: store, inbox: inbox)
        model.start()
        model.receive([StuckPromise(whole: [])])
        #expect(received.count == 1)
        #expect(nextStart().items.isEmpty && received.isEmpty)

        // One of two is whole, and nothing tells which.
        model.receive([StuckPromise(whole: ["Whole.jpg"])])
        try await eventually("the first arrived") { model.items.count == 1 }
        try FileManager.default.removeItem(at: store.folder.appending(path: "shelf.json"))
        #expect(names(nextStart()) == ["Half.mov", "Whole.jpg"])
    }

    /// Show in Finder leads there, and an app saves next to the file it opened.
    @Test func aFileSavedBesideAReceivedOneIsNotDeletedWithIt() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        model.start()
        model.setVisible(true)
        model.receive(Data("x".utf8), named: "Photo.jpg")
        let photo = try #require(model.items.first?.file?.url), edited = photo.deletingLastPathComponent().appending(path: "Photo edited.jpg")
        try Data("y".utf8).write(to: edited)
        model.clear()
        model.setVisible(false)
        #expect(!FileManager.default.fileExists(atPath: photo.path) && FileManager.default.fileExists(atPath: edited.path))
        #expect(names(nextStart()) == ["Photo edited.jpg"])
    }

    /// Terminal takes only the path, and a browser keeps its copy for itself. Neither is a reason to delete what may be the only one.
    @Test func aReceivedFileLeavesOnlyOnceItsCopyIsWhole() async throws {
        let preferences = Preferences(defaults: nil), files = FileManager.default
        let model = ShelfModel(store: store, preferences: preferences, inbox: inbox)
        model.start()
        for name in ["Photo.txt", "Marker.txt"] { model.receive(Data("received".utf8), named: name) }
        model.add(files: [try makeFile("Mine.txt")])
        _ = drop(["words" as NSString], on: model)
        func dragOut() { model.draggedOut(Set(model.items.map(\.id)), asksFirst: false, in: folder.path) }
        dragOut()
        #expect(model.items.count == 4)
        preferences.values.shelfOptions.keepsAfterDragOut = false
        dragOut()
        #expect(names(model) == ["Marker.txt", "Photo.txt"], "What is only a reference leaves as before")

        let places = ["private/tmp", "Library/Caches", "Target"].map { folder.appending(path: $0) }
        for place in places { try files.createDirectory(at: place, withIntermediateDirectories: true) }
        for place in places.dropLast() { try Data("received".utf8).write(to: place.appending(path: "Photo.txt")) }
        let copy = places[2].appending(path: "Photo.txt")
        try Data("rece".utf8).write(to: copy)
        try await Task.sleep(for: .seconds(1))
        try Data("received".utf8).write(to: places[2].appending(path: "Marker.txt"))
        try await eventually("the whole copy is seen") { model.items.count == 1 }
        #expect(names(model) == ["Photo.txt"], "Half a copy is none")
        let rest = try FileHandle(forWritingTo: copy)
        try rest.seekToEnd()
        try rest.write(contentsOf: Data("ived".utf8))
        try rest.close()
        try await eventually("the rest arrived") { model.items.isEmpty }
        model.setVisible(false)
        #expect(received.count == 2, "the other app may still be reading")
        model.stop()
    }

    private struct FolderPromise: ShelfPromise {
        func deliver(to folder: URL, done: @escaping @Sendable (Result<URL, any Error>) -> Void) -> Int {
            let url = folder.appending(path: "Album", directoryHint: .isDirectory)
            done(Result { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }.map { url })
            return 1
        }
    }

    /// Whether all of it arrived cannot be told without looking inside.
    @Test func aReceivedFolderStays() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.shelfOptions.keepsAfterDragOut = false
        let model = ShelfModel(store: store, preferences: preferences, inbox: inbox)
        model.start()
        model.receive([FolderPromise()])
        try await eventually("it arrived") { model.items.count == 1 }
        model.receive(Data("x".utf8), named: "Marker.txt")
        model.draggedOut(Set(model.items.map(\.id)), asksFirst: true, in: folder.path)
        try FileManager.default.createDirectory(at: folder.appending(path: "Target/Album"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appending(path: "Target/Marker.txt"))
        try await eventually("the file leaves") { model.items.count == 1 }
        #expect(names(model) == ["Album"])
        model.stop()
    }

    /// Finder reports a copy before it asks. Stop leaves nothing behind, Keep Both adds a number.
    @Test func anItemLeavesOnlyOnceFinderReallyCopiedIt() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.shelfOptions.keepsAfterDragOut = false
        let model = ShelfModel(store: store, preferences: preferences, inbox: inbox)
        model.start()
        model.add(files: [try makeFile("Stopped.txt"), try makeFile("Kept.txt")])
        let target = folder.appending(path: "Target"), start = ShelfArrivals.now
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        model.draggedOut(Set(model.items.map(\.id)), asksFirst: true, since: start, in: folder.path)
        #expect(model.items.count == 2, "Nothing arrived yet")
        try Data("x".utf8).write(to: target.appending(path: "Kept 2.txt"))
        try await eventually("the copy is seen") { model.items.count == 1 }
        #expect(model.items.map(\.name) == ["Stopped.txt"])
        model.stop()
    }

    /// A build writes thousands of files while the shelf waits for one copy. Only a name that could be the copy is worth the main thread.
    @Test func filesThatCannotBeTheCopyCostTheMainThreadNothing() async throws {
        let model = ShelfModel(store: store, inbox: inbox)
        model.start()
        model.add(files: [try makeFile("Report.pdf")])
        let build = folder.appending(path: "Build"), target = folder.appending(path: "Target")
        for place in [build, target] { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
        var arrived = 0
        let arrivals = ShelfArrivals(of: model.items, received: [], in: folder.path, since: ShelfArrivals.now) { _ in arrived += 1 }
        for number in 0..<2000 { try Data().write(to: build.appending(path: "part-\(number).o")) }
        // macOS leaves out file events for a moment after so many, on any thread. This test is about what the others cost.
        try await Task.sleep(for: .seconds(1.5))
        try Data("x".utf8).write(to: target.appending(path: "Report 2.pdf"))
        try await eventually("the copy is seen") { arrived == 1 }
        #expect(arrivals.looked <= 2, "\(arrivals.looked) names were looked at on the main thread")
        model.stop()
    }

    /// After Stop, somebody puts the older file in the Trash. It has the name the shelf waits for, and jpy may have the only copy of the new one.
    @Test func anOlderFileThatMovesIsNotTheCopy() async throws {
        let preferences = Preferences(defaults: nil), target = folder.appending(path: "Target"), trash = folder.appending(path: ".Trash")
        preferences.values.shelfOptions.keepsAfterDragOut = false
        for place in [target, trash] { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
        let older = target.appending(path: "Photo.txt")
        try Data("older".utf8).write(to: older)
        let model = ShelfModel(store: store, preferences: preferences, inbox: inbox)
        model.start()
        model.receive(Data("new".utf8), named: "Photo.txt")
        model.add(files: [try makeFile("Marker.txt")])
        // macOS reports the older file a moment after it was made.
        try await Task.sleep(for: .seconds(1))
        model.draggedOut(Set(model.items.map(\.id)), asksFirst: true, since: ShelfArrivals.now, in: folder.path)
        try FileManager.default.moveItem(at: older, to: trash.appending(path: "Photo.txt"))
        try await Task.sleep(for: .seconds(1))
        try Data("x".utf8).write(to: target.appending(path: "Marker.txt"))
        try await eventually("the real copy is seen") { !model.items.contains { $0.name == "Marker.txt" } }
        #expect(model.items.map(\.name) == ["Photo.txt"])
        model.stop()
    }

    /// The disk was full, has room again, and jpy quits before anybody opens the shelf.
    @Test func quittingSavesWhatAFullDiskRefused() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        model.start()
        model.receive(Data("a".utf8), named: "First.txt")
        let access = FileManager.default
        try access.setAttributes([.posixPermissions: 0o500], ofItemAtPath: store.folder.path)
        defer { try? access.setAttributes([.posixPermissions: 0o700], ofItemAtPath: store.folder.path) }
        model.receive(Data("b".utf8), named: "Second.txt")
        try #require(model.saveFailed && model.items.count == 2)
        try access.setAttributes([.posixPermissions: 0o700], ofItemAtPath: store.folder.path)
        inbox.post(name: NSApplication.willTerminateNotification, object: nil)

        let next = ShelfModel(store: store, inbox: NotificationCenter())
        next.start()
        next.setVisible(true)
        #expect(Set(next.items.map(\.name)) == ["First.txt", "Second.txt"] && received.count == 2)
    }

    @Test(arguments: [("/b/Report.pdf", true), ("/b/report.PDF", true), ("/b/Report 2.pdf", true), ("/b/Report copy.pdf", true), ("/a/Report.pdf", false),
                      ("/b/Reports.pdf", false), ("/b/Report 2.txt", false), ("/b/.Report.pdf.swp", false)])
    func onlyACopyCountsAsArrived(path: String, expected: Bool) {
        #expect(ShelfArrivals.isCopy(path, of: "/a/Report.pdf") == expected)
    }

    @Test(arguments: [("/Users/sam/Desktop/a.jpg", true), ("/Volumes/Stick/a.jpg", true), ("/Users/sam/Library/Mobile Documents/com~apple~CloudDocs/a.jpg", true),
                      ("/Users/sam/Library/CloudStorage/Dropbox/a.jpg", true), ("/Users/sam/Library/Containers/com.apple.mail/Data/a.jpg", false),
                      ("/Users/sam/Library/Application Support/jpy/shelf-files/1/a.jpg", false), ("/private/var/folders/x/a.jpg", false)])
    func onlyAPlaceOfThePersonKeepsACopy(path: String, expected: Bool) { #expect(ShelfArrivals.isKept(path) == expected) }

    // MARK: Drop actions

    // MARK: Pictures and pasting

    private var made: URL { folder.appending(path: "Pictures/jpy") }

    /// Red on the left, see-through on the right.
    private func makePicture(_ name: String, _ width: Int, _ height: Int, as type: NSBitmapImageRep.FileType = .png) throws -> URL {
        let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        NSColor.red.setFill()
        CGRect(x: 0, y: 0, width: width / 2, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        let url = folder.appending(path: name)
        try #require(image.representation(using: type, properties: [:])).write(to: url)
        return url
    }

    @Test func newPicturesLeaveTheOriginalAlone() throws {
        let original = try makePicture("Plan.png", 2000, 1000), before = try Data(contentsOf: original)
        let jpeg = try ShelfPicture.make(.jpeg, from: original, in: self.made)[0], small = try ShelfPicture.make(.smaller, from: original, in: self.made)[0]
        #expect(jpeg.lastPathComponent == "Plan.jpg" && small.lastPathComponent == "Plan small.png")
        let flat = try #require(NSBitmapImageRep(data: Data(contentsOf: jpeg))), little = try #require(NSBitmapImageRep(data: Data(contentsOf: small)))
        #expect(flat.pixelsWide == 2000 && little.pixelsWide == 1600 && little.pixelsHigh == 800 && little.hasAlpha)
        let corner = try #require(flat.colorAt(x: 1900, y: 500)?.usingColorSpace(.sRGB))
        #expect(corner.redComponent > 0.95 && corner.blueComponent > 0.95, "See-through turns white, not black")
        #expect(try Data(contentsOf: original) == before)
        // A second one never replaces the first, and a small picture is never blown up.
        #expect(try ShelfPicture.make(.jpeg, from: original, in: self.made)[0].lastPathComponent == "Plan 2.jpg")
        let icon = try ShelfPicture.make(.smaller, from: makePicture("Icon.png", 40, 20), in: self.made)[0]
        #expect(NSBitmapImageRep(data: try Data(contentsOf: icon))?.pixelsWide == 40)
        #expect(throws: (any Error).self) { try ShelfPicture.make(.png, from: self.makeFile("Broken.jpg"), in: self.made) }
    }

    @Test func onlyPicturesThatKeepTheirLookAreOffered() {
        let names = ["a.HEIC", "a.png", "a.jpg", "a.tiff", "a.gif", "a.svg", "a.pdf", "a"]
        #expect(names.filter { ShelfPicture.canChange(URL(filePath: "/x/" + $0)) } == ["a.HEIC", "a.png", "a.jpg", "a.tiff"])
    }

    @Test func newPicturesStayAfterLeavingTheShelf() async throws {
        let model = ShelfModel(store: store, inbox: inbox, made: self.made), original = try makePicture("Plan.png", 20, 20)
        model.setVisible(true)
        model.add(files: [original])
        model.makePictures(.jpeg, from: [original])
        try await eventually("makes it") { model.items.count == 2 }
        let made = try #require(model.items.first?.file?.url)
        #expect(made.lastPathComponent == "Plan.jpg" && model.notice == .saved && model.arriving == 0)
        model.clear()
        model.setVisible(false)
        #expect(FileManager.default.fileExists(atPath: made.path) && FileManager.default.fileExists(atPath: original.path))
    }

    @Test func aScreenshotOnTheClipboardBecomesAPicture() async throws {
        let model = ShelfModel(store: store, inbox: inbox, made: self.made), picture = try Data(contentsOf: makePicture("Shot.png", 20, 20))
        pasteboard.clearContents()
        pasteboard.setData(picture, forType: .png)
        model.paste(from: pasteboard)
        try await eventually("saves it") { model.items.count == 1 }
        let file = try #require(model.items.first?.file?.url)
        #expect(file.lastPathComponent.hasPrefix("Pasted picture ") && file.deletingLastPathComponent().lastPathComponent == "jpy")
        #expect(try Data(contentsOf: file) == picture)
        // Copied cells come with a picture of themselves.
        pasteboard.clearContents()
        pasteboard.setData(picture, forType: .png)
        pasteboard.setString("A1", forType: .string)
        model.paste(from: pasteboard)
        #expect(model.items.first?.content == .text("A1"))
        pasteboard.clearContents()
        model.paste(from: pasteboard)
        #expect(model.items.count == 2 && model.notice == .nothingToPaste)
    }

    @Test func oneBadPictureDoesNotLoseTheOthers() async throws {
        let model = ShelfModel(store: store, inbox: inbox, made: self.made)
        let files = try [makePicture("A.png", 20, 20), makeFile("Broken.png"), makePicture("B.png", 20, 20)]
        model.makePictures(.jpeg, from: files)
        try await eventually("ends") { model.arriving == 0 }
        #expect(model.items.compactMap(\.file?.name) == ["A.jpg", "B.jpg"] && model.notice == .pictureFailed)
    }

    /// Three pictures in one file.
    private func makeSeveral(_ name: String, as type: UTType) throws -> URL {
        let url = folder.appending(path: name), page = try #require(NSBitmapImageRep(data: Data(contentsOf: makePicture("Page.png", 30, 20)))?.cgImage)
        let file = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 3, nil))
        for _ in 0..<3 { CGImageDestinationAddImage(file, page, nil) }
        try #require(CGImageDestinationFinalize(file))
        return url
    }

    @Test func everyPageBecomesAPicture() throws {
        let scan = try makeSeveral("Scan.tiff", as: .tiff)
        #expect(try ShelfPicture.make(.jpeg, from: scan, in: self.made).map(\.lastPathComponent) == ["Scan page 1.jpg", "Scan page 2.jpg", "Scan page 3.jpg"])
        #expect(try ShelfPicture.make(.smaller, from: scan, in: self.made).last?.lastPathComponent == "Scan page 3 small.jpg")
    }

    @Test func animationsAreLeftAlone() async throws {
        let moving = try makeSeveral("Moving.png", as: .png), model = ShelfModel(store: store, inbox: inbox, made: self.made)
        model.makePictures(.jpeg, from: [moving, try makePicture("Still.png", 20, 20)])
        try await eventually("ends") { model.arriving == 0 }
        #expect(model.items.compactMap(\.file?.name) == ["Still.jpg"] && model.notice == .animated)
    }

    @Test func namesOfAnyLengthFit() throws {
        let long = String(repeating: "é", count: 120)
        let made = try ShelfMade.save(Data(), named: long + long, type: "png", in: self.made)
        #expect(made.lastPathComponent.hasPrefix(long.prefix(100)) && made.pathExtension == "png")
        #expect(try ShelfMade.save(Data(), named: long + long, type: "png", in: self.made) != made)
    }

    @Test func aFileThatIsAlreadyThereIsNeverReplaced() throws {
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        let source = folder.appending(path: "notes.txt")
        for name in ["notes.zip", "notes.png"] { try Data("mine".utf8).write(to: made.appending(path: name)) }
        try Data("text".utf8).write(to: source)
        #expect(try ShelfZip.archive([source], in: made).lastPathComponent == "notes 2.zip")
        #expect(try ShelfMade.save(Data("new".utf8), named: "notes", type: "png", in: made).lastPathComponent == "notes 2.png")
        for name in ["notes.zip", "notes.png"] { #expect(try Data(contentsOf: made.appending(path: name)) == Data("mine".utf8)) }
    }

    @Test func aFolderKeepsItsWholeNameWhenZipped() throws {
        let release = folder.appending(path: "jpy v1.2")
        try FileManager.default.createDirectory(at: release, withIntermediateDirectories: true)
        #expect(ShelfZip.name(for: [release]) == "jpy v1.2")
        #expect(try ShelfZip.name(for: [makeFile("a.txt")]) == "a")
    }

    /// A zip that is ready a moment after something was removed.
    @Test func whatArrivesByItselfLeavesUndoAlone() async throws {
        let model = ShelfModel(store: store, inbox: inbox, made: self.made)
        model.setVisible(true)
        model.receive(Data("x".utf8), named: "Photo.jpg")
        let photo = try #require(model.items.first?.file?.path)
        model.zip([try makeFile("a.txt")])
        model.clear()
        try await eventually("zip arrives") { model.arriving == 0 }
        model.undoRemove()
        #expect(model.items.compactMap(\.file?.name) == ["a.zip", "Photo.jpg"])
        model.setVisible(false)
        #expect(FileManager.default.fileExists(atPath: photo))
    }

    @Test func promisedFilesAreZippedTogether() async throws {
        let model = ShelfModel(store: store, inbox: inbox, made: self.made)
        model.receive([FakePromise(name: "a.jpg"), FakePromise(name: "b.jpg"), FakePromise()], then: .action(.zip))
        try await eventually("zips") { model.arriving == 0 && model.items.contains { $0.name.hasSuffix(".zip") } }
        #expect(Set(model.items.map(\.name)) == ["a.jpg", "b.jpg", "Archive.zip"])
    }

    @Test func onePromiseCanDeliverSeveralFiles() async throws {
        let model = ShelfModel(store: store, preferences: Preferences(defaults: MemoryDefaults()), inbox: inbox, made: self.made)
        model.receive([BatchPromise()], then: .action(.zip))
        try await eventually("files arrive") { model.items.filter { $0.name.hasSuffix(".jpg") }.count == 2 }
        try await eventually("the zip arrives") { model.items.contains { $0.name.hasSuffix(".zip") } }
        #expect(model.arriving == 0)
        let archive = try #require(model.items.first { $0.name.hasSuffix(".zip") }?.file?.url)
        let listing = Process()
        let output = Pipe()
        listing.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        listing.arguments = ["-Z", "-1", archive.path]
        listing.standardOutput = output
        try listing.run()
        let names = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        listing.waitUntilExit()
        #expect(listing.terminationStatus == 0)
        #expect(Set(names.split(separator: "\n").map { String($0) }) == ["a.jpg", "b.jpg"])
    }

    private struct BatchPromise: ShelfPromise {
        func deliver(to folder: URL, done: @escaping @Sendable (Result<URL, any Error>) -> Void) -> Int {
            let names = ["a.jpg", "b.jpg"]
            for name in names {
                let url = folder.appending(path: name)
                do {
                    try Data(name.utf8).write(to: url)
                    done(.success(url))
                } catch {
                    done(.failure(error))
                }
            }
            return names.count
        }
    }

    @Test func theTitleCarriesEverythingOrTheSelection() throws {
        let model = ShelfModel(store: store, inbox: inbox)
        model.add(files: try ["a.txt", "b.txt", "c.txt"].map(makeFile))
        #expect(model.carried.map(\.name) == ["a.txt", "b.txt", "c.txt"])
        model.select(model.items[1].id)
        #expect(model.carried.map(\.name) == ["b.txt"])
        model.toggleAll()
        #expect(model.selection.count == 3)
        model.toggleAll()
        #expect(model.selection.isEmpty)
    }

    @Test func zipsWithoutTouchingTheOriginals() async throws {
        let model = ShelfModel(store: store, inbox: inbox, made: self.made)
        let sub = folder.appending(path: "sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let a = try makeFile("a.txt"), b = sub.appending(path: "a.txt")
        try Data("b".utf8).write(to: b)
        pasteboard.clearContents()
        pasteboard.writeObjects([a as NSURL, b as NSURL])
        #expect(model.accept(pasteboard, in: .action(.zip)))
        try await eventually("zip arrives") { model.arriving == 0 }
        let zip = try #require(model.items.first?.file)
        #expect(model.items.count == 1 && zip.name == "Archive.zip")
        #expect([a, b].allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(ShelfZip.uniqueNames(["a.txt", "A.txt", "a.txt", "b"]) == ["a.txt", "A 2.txt", "a 3.txt", "b"])
        #expect(model.notice == .saved)
        model.zip([a, b])
        try await eventually("the second zip arrives") { model.arriving == 0 }
        #expect(Set(model.items.compactMap(\.file?.name)) == ["Archive.zip", "Archive 2.zip"])
        // The person's own now, so they outlive the shelf.
        model.remove(Set(model.items.map(\.id)))
        model.setVisible(false)
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: made.path)) == ["Archive.zip", "Archive 2.zip"])
    }

    @Test func zipLeavesOutWhereFilesCameFrom() throws {
        let file = try makeFile("report.txt"), slot = file.deletingLastPathComponent().appending(path: "slot-\(UUID().uuidString)")
        #expect(setxattr(file.path, "com.apple.metadata:kMDItemWhereFroms", "private", 7, 0, 0) == 0)
        let zip = try ShelfZip.archive([file], in: slot), out = slot.appending(path: "out")
        let unzip = Process()
        unzip.executableURL = URL(filePath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, out.path]
        try unzip.run()
        unzip.waitUntilExit()
        let copy = out.appending(path: "report.txt")
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path) == ["report.txt"])
        #expect(try Data(contentsOf: copy) == Data(contentsOf: file))
        #expect(getxattr(copy.path, "com.apple.metadata:kMDItemWhereFroms", nil, 0, 0, 0) == -1)
    }

    @Test func dropZonesFollowThePointer() {
        let size = CGSize(width: 300, height: 156), all = ShelfDropAction.allCases
        #expect(ShelfDropZone.at(CGPoint(x: 150, y: 20), in: size, actions: all) == .keep)
        #expect(ShelfDropZone.at(CGPoint(x: 20, y: 130), in: size, actions: all) == .action(.airDrop))
        #expect(ShelfDropZone.at(CGPoint(x: 150, y: 130), in: size, actions: all) == .action(.copyPath))
        #expect(ShelfDropZone.at(CGPoint(x: 280, y: 130), in: size, actions: all) == .action(.zip))
        #expect(ShelfDropZone.at(CGPoint(x: 280, y: 130), in: size, actions: []) == .keep)
    }

    @Test func holdsAlwaysBalance() {
        let model = ShelfModel(store: nil), state = NotchState()
        model.actions.state = state
        model.actions.hold(.share)
        model.actions.hold(.share)
        model.actions.hold(.openPanel)
        #expect(state.holds == 2)
        model.setVisible(false)
        #expect(state.holds == 1)
        model.actions.release(.share)
        model.actions.release(.openPanel)
        #expect(state.holds == 0)
    }
}

@MainActor @Suite struct MirrorTests {
    private final class FakeCamera: MirrorCamera {
        let session = AVCaptureSession()
        var onEvent: ((CameraEvent) -> Void)?
        var isRunning = false
        var starts: [String?] = []
        var completions: [@MainActor (Result<CameraFeed, CameraProblem>) -> Void] = []

        func start(preferred: String?, completion: @escaping @MainActor (Result<CameraFeed, CameraProblem>) -> Void) {
            isRunning = true
            starts.append(preferred)
            completions.append(completion)
        }
        func stop() { isRunning = false }

        var picture: Data?
        var photos = 0
        func takePhoto(completion: @escaping @MainActor (Data?) -> Void) {
            photos += 1
            completion(picture)
        }
        func findCameras(completion: @escaping @MainActor ([CameraOption]) -> Void) {
            completion([CameraOption(id: "a", name: "Built in", isBuiltIn: true)])
        }
    }

    private let camera = FakeCamera()
    private let feed: CameraFeed = {
        let options = [CameraOption(id: "a", name: "Built in", isBuiltIn: true), CameraOption(id: "b", name: "Desk", isBuiltIn: false)]
        return CameraFeed(active: options[0], options: options)
    }()

    private func model(_ status: AVAuthorizationStatus = .authorized, request: @escaping @MainActor () async -> Bool = { true },
                       preferences: Preferences? = nil, pasteboard: NSPasteboard = .withUniqueName(), inbox: NotificationCenter = NotificationCenter()) -> MirrorModel {
        MirrorModel(camera: camera, access: CameraAccess(status: { status }, request: request), preferences: preferences, pasteboard: pasteboard, inbox: inbox)
    }

    @Test func staysOffUntilAsked() {
        let model = model()
        model.start()
        model.setVisible(true)
        #expect(model.phase == .off && camera.starts.isEmpty)
    }

    @Test func startsWhenMirrorItselfIsOpenedButNotOnAPage() {
        let preferences = Preferences(defaults: nil)
        (preferences.values.pages, preferences.values.pinned) = ([Page(left: .mirror, right: nil)], [])
        let services = Services(preferences: preferences, mirror: model(preferences: preferences))
        services.viewAppeared(.mirror)
        #expect(camera.starts.isEmpty)
        services.state.solo = .mirror
        // The new view comes before the old one goes.
        services.viewAppeared(.mirror)
        services.viewDisappeared(.mirror)
        #expect(camera.starts.count == 1 && camera.isRunning)
        services.state.solo = nil
        services.viewDisappeared(.mirror)
        #expect(!camera.isRunning && services.mirror.phase == .off)
    }

    /// Search opens it there when Mirror is not in the notch. Until macOS allows the camera, Start asks.
    @Test(arguments: [true, false]) func startsInItsOwnWindowOnceTheCameraIsAllowed(isAllowed: Bool) {
        TestWindows.refusesOtherProcesses
        var questions = 0
        let preferences = Preferences(defaults: nil), area = CGRect(x: 0, y: 0, width: 1470, height: 900)
        let services = Services(preferences: preferences, mirror: model(isAllowed ? .authorized : .notDetermined, request: { questions += 1; return true }, preferences: preferences))
        services.standalone = StandaloneWindows(services: services, defaults: nil, screen: .init(present: { _ in }, focus: { _ in }, isClickInApp: { true }, areas: { [area] }, main: { area }, pointer: { .zero }))
        services.standalone.show(.mirror)
        #expect(camera.starts.count == (isAllowed ? 1 : 0) && questions == 0)
        services.standalone.close(.mirror)
        #expect(!camera.isRunning && services.mirror.phase == .off)
    }

    @Test func openingMirrorNeverAsksForTheCamera() async throws {
        var questions = 0
        let preferences = Preferences(defaults: nil)
        let services = Services(preferences: preferences, mirror: model(.notDetermined, request: { questions += 1; return true }, preferences: preferences))
        services.state.solo = .mirror
        services.viewAppeared(.mirror)
        #expect(services.mirror.phase == .off && services.mirror.asksFirst)
        services.mirror.turnOn()
        try await eventually("the camera starts") { camera.starts.count == 1 }
        #expect(questions == 1)
    }

    @Test func aStopBeatsALateStart() {
        let model = model()
        model.setVisible(true)
        model.turnOn()
        model.turnOff()
        camera.completions[0](.success(feed))
        #expect(model.phase == .off && !camera.isRunning)
    }

    @Test func hidingStopsTheCamera() {
        let model = model()
        model.setVisible(true)
        model.turnOn()
        camera.completions[0](.success(feed))
        #expect(model.phase == .live)
        model.setVisible(false)
        #expect(model.phase == .off && !camera.isRunning)
    }

    @Test func replacingTheViewKeepsTheCameraUsable() {
        let model = model()
        model.setVisible(true)
        model.setVisible(true)
        model.setVisible(false)
        model.turnOn()
        #expect(model.phase == .starting)
        model.setVisible(false)
        #expect(model.phase == .off && !camera.isRunning)
    }

    @Test func hidingDuringThePromptNeverStarts() async {
        var answer: CheckedContinuation<Bool, Never>?
        let model = model(.notDetermined) { await withCheckedContinuation { answer = $0 } }
        model.setVisible(true)
        model.turnOn()
        while answer == nil { await Task.yield() }
        model.setVisible(false)
        answer?.resume(returning: true)
        for _ in 0..<20 { await Task.yield() }
        #expect(model.phase == .off && camera.starts.isEmpty)
    }

    @Test func reportsPermissionAndDisconnect() {
        let denied = model(.denied)
        denied.setVisible(true)
        denied.turnOn()
        #expect(denied.phase == .denied && camera.starts.isEmpty)

        let model = model()
        model.setVisible(true)
        model.turnOn()
        camera.completions[0](.success(feed))
        camera.onEvent?(.interrupted)
        #expect(model.phase == .interrupted)
        camera.onEvent?(.stopped(.disconnected))
        #expect(model.phase == .problem(.disconnected) && !camera.isRunning)
    }

    @Test func switchingUsesTheNextCamera() {
        let model = model()
        model.setVisible(true)
        model.turnOn()
        camera.completions[0](.success(feed))
        model.switchCamera()
        #expect(camera.starts == [nil, "b"])
        #expect(CameraOption.builtInFirst(feed.options.reversed()).map(\.id) == ["a", "b"])
    }

    // MARK: Options

    private func live(_ model: MirrorModel) -> MirrorModel {
        model.setVisible(true)
        model.turnOn()
        camera.completions.last?(.success(feed))
        return model
    }

    /// Red on the left, blue on the right.
    private func picture() throws -> Data {
        let context = try #require(CGContext(data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 40, y: 0, width: 40, height: 40))
        let image = try #require(context.makeImage())
        return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    @Test func theCameraChoiceIsRemembered() async throws {
        let preferences = Preferences(defaults: nil)
        let model = live(model(preferences: preferences))
        model.switchCamera()
        camera.completions.last?(.success(feed))
        #expect(preferences.values.mirrorOptions.camera == "b")
        preferences.values.mirrorOptions.camera = nil
        try await eventually("settings move a running picture") { camera.starts == [nil, "b", nil] }
        camera.completions.last?(.success(feed))
        preferences.values.mirrorOptions.zoom = 2
        for _ in 0..<20 { await Task.yield() }
        #expect(camera.starts.count == 3 && model.phase == .live)
    }

    @Test func zoomStaysInRangeAndIsSavedOnce() {
        let preferences = Preferences(defaults: nil)
        let model = live(model(preferences: preferences))
        #expect([1, 1.3, 1.5, 2, 3].map(MirrorOptions.nextZoom) == [1.5, 1.5, 2, 3, 1])
        model.pinched(by: 0.5, isOver: false)
        #expect(model.zoom == 1.5 && preferences.values.mirrorOptions.zoom == 1)
        model.pinched(by: 9, isOver: false)
        model.pinched(by: 0, isOver: true)
        #expect(model.pinch == nil && preferences.values.mirrorOptions.zoom == 3)
    }

    @Test func photosLookLikeTheMirror() throws {
        func colors(zoom: Double, isFlipped: Bool) throws -> (size: CGSize, leftIsRed: Bool) {
            let data = try #require(MirrorPhoto.develop(picture(), zoom: zoom, isFlipped: isFlipped))
            let image = try #require(NSBitmapImageRep(data: data))
            let color = try #require(image.colorAt(x: 2, y: 10))
            return (CGSize(width: image.pixelsWide, height: image.pixelsHigh), color.redComponent > color.blueComponent)
        }
        let plain = try colors(zoom: 1, isFlipped: false), flipped = try colors(zoom: 2, isFlipped: true)
        #expect(plain.size == CGSize(width: 80, height: 40) && plain.leftIsRed)
        #expect(flipped.size == CGSize(width: 40, height: 20) && !flipped.leftIsRed)
        #expect(MirrorPhoto.develop(Data("nope".utf8), zoom: 1, isFlipped: true) == nil)
    }

    @Test func photosGoWhereAsked() async throws {
        let preferences = Preferences(defaults: nil), pasteboard = NSPasteboard.withUniqueName(), inbox = NotificationCenter()
        defer { pasteboard.releaseGlobally() }
        var names: [String] = []
        let observer = inbox.addObserver(forName: ShelfInbox.name, object: nil, queue: nil) { note in
            MainActor.assumeIsolated { names.append(ShelfInbox.read(note)?.name ?? "") }
        }
        defer { inbox.removeObserver(observer) }
        camera.picture = try picture()
        let model = model(preferences: preferences, pasteboard: pasteboard, inbox: inbox)
        model.takePhoto()
        #expect(camera.photos == 0, "nothing to take while off")
        _ = live(model)
        model.takePhoto()
        try await eventually("photo on the shelf") { model.photo == .saved(.shelf) }
        #expect(names.count == 1 && names[0].hasPrefix("Photo ") && names[0].hasSuffix(".jpg") && !names[0].contains(":"))

        preferences.values.mirrorOptions.photos = .clipboard
        model.takePhoto()
        try await eventually("photo on the clipboard") { model.photo == .saved(.clipboard) }
        #expect(NSImage(pasteboard: pasteboard) != nil && names.count == 1)

        camera.picture = nil
        model.takePhoto()
        try await eventually("failure is shown") { model.photo == .failed }
    }

    @Test func demoNeverLooksForCameras() {
        let model = model()
        model.loadDemo()
        model.findCameras()
        #expect(model.cameras.isEmpty)
    }
}
