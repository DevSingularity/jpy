import AppKit
import Testing
@testable import JPYKit

/// Dragging out moves as in Finder. Whatever goes wrong at the other end, no file may be lost.
@MainActor @Suite final class ShelfMovingTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-moving-\(UUID().uuidString)").resolvingSymlinksInPath()
    private let pasteboard = NSPasteboard.withUniqueName()
    private let inbox = NotificationCenter()
    private let preferences = Preferences(defaults: nil)
    private let target: URL
    private let locked: URL

    init() throws {
        (target, locked) = (folder.appending(path: "Target"), folder.appending(path: "Locked"))
        for place in [target, locked] { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
    }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    private func makeShelf(keeps: Bool = true) -> ShelfModel {
        preferences.values.shelfOptions.keepsAfterDragOut = keeps
        let model = ShelfModel(store: ShelfStore(folder: folder.appending(path: "store")), preferences: preferences, inbox: inbox, made: folder.appending(path: "Pictures/jpy"))
        model.start()
        return model
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = folder.appending(path: name)
        try Data(name.utf8).write(to: url)
        return url
    }

    private func path(_ name: String, on model: ShelfModel) -> String? { model.items.first { $0.name == name }?.file?.path }

    /// macOS has two names for the folder of the tests.
    private func places(_ items: [ShelfItem]) -> [String] { items.compactMap { $0.file?.url.resolvingSymlinksInPath().path } }

    // MARK: The other end

    private enum Mishap: String, CaseIterable { case none, stopsHalfway, refuses, fullDisk, lockedFolder }

    private struct Stopped: Error {}

    /// What Finder does with what it is offered: a move is one step on the same disk, and a copy grows.
    private func finder(takes files: [URL], offered: NSDragOperation, into folder: URL, holdsCommand: Bool = false, _ mishap: Mishap = .none) -> NSDragOperation {
        guard mishap != .refuses else { return [] }
        func disk(_ url: URL) -> Int? { try? FileManager.default.attributesOfItem(atPath: url.path)[.systemNumber] as? Int }
        let isSameDisk = files.first.flatMap(disk) == disk(folder)
        let moves = offered.contains(.move) && (isSameDisk || holdsCommand)
        for file in files {
            let place = folder.appending(path: file.lastPathComponent)
            do {
                if moves, isSameDisk, mishap != .stopsHalfway {
                    try FileManager.default.moveItem(at: file, to: place)
                    continue
                }
                let data = try Data(contentsOf: file)
                try Data().write(to: place, options: .withoutOverwriting)
                let copy = try FileHandle(forWritingTo: place)
                defer { try? copy.close() }
                try copy.write(contentsOf: data.prefix(data.count / 2))
                if mishap == .stopsHalfway { throw Stopped() }
                try copy.write(contentsOf: data.dropFirst(data.count / 2))
                try copy.synchronize()
                if moves { try FileManager.default.removeItem(at: file) }
            } catch { break }
        }
        return moves ? .move : .copy
    }

    /// Received from another app, pasted, and made here. Then one the person already had.
    private func fill(_ model: ShelfModel) async throws -> [String: Data] {
        // Longer than what a full disk still takes.
        let photo = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 / 7) })
        model.receive(photo, named: "Received.jpg")
        let picture = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 300, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]))
        pasteboard.clearContents()
        pasteboard.setData(picture, forType: .png)
        model.paste(from: pasteboard)
        let own = try makeFile("Own.txt")
        model.zip([own])
        try await eventually("pasted and zipped") { model.arriving == 0 }
        model.add(files: [own])
        try #require(model.items.count == 4)
        return try Dictionary(uniqueKeysWithValues: model.items.map { try ($0.name, Data(contentsOf: #require($0.file).url)) })
    }

    @Test(arguments: [true, false]) func noMishapAtTheOtherEndLosesAFile(keeps: Bool) async throws {
        let disk = try TinyDisk()
        try disk.fill()
        for mishap in Mishap.allCases where mishap != .none {
            try? FileManager.default.removeItem(at: folder.appending(path: "store"))
            try? FileManager.default.removeItem(at: folder.appending(path: "Pictures"))
            let model = makeShelf(keeps: keeps), before = try await fill(model)
            let place = mishap == .fullDisk ? disk.folder : mishap == .lockedFolder ? locked : target
            for item in model.items {
                let start = ShelfArrivals.now, offered = model.operations(for: [item])
                let operation = finder(takes: [try #require(item.file).url], offered: offered, into: place, holdsCommand: true, mishap)
                if !operation.isEmpty { model.draggedOut([item.id], operation: operation, asksFirst: true, since: start, in: folder.path) }
            }
            // One that does arrive shows that the shelf has looked by now.
            model.add(files: [try makeFile("Marker.txt")])
            let marker = try #require(model.items.first), start = ShelfArrivals.now
            let operation = finder(takes: [try #require(marker.file).url], offered: model.operations(for: [marker]), into: target)
            model.draggedOut([marker.id], operation: operation, asksFirst: true, since: start, in: folder.path)
            try await eventually("the marker arrived") { path("Marker.txt", on: model) != folder.appending(path: "Marker.txt").path }

            for (name, data) in before {
                let place = try #require(path(name, on: model), "\(name) left the shelf after \(mishap)")
                #expect(FileManager.default.contents(atPath: place) == data, "\(name) after \(mishap)")
            }
            model.setVisible(true)
            model.setVisible(false)
            #expect(before.keys.allSatisfy { path($0, on: model).map(FileManager.default.fileExists) == true }, "Clearing up took one, \(mishap)")
            model.stop()
            for place in [target, disk.folder] {
                for name in try FileManager.default.contentsOfDirectory(atPath: place.path) where before[name] != nil || name == "Marker.txt" {
                    try FileManager.default.removeItem(at: place.appending(path: name))
                }
            }
            try disk.fill()
        }
    }

    // MARK: What is offered

    @Test func onlyWhatBelongsToThePersonMayMove() async throws {
        let model = makeShelf()
        _ = try await fill(model)
        model.add(files: [try makeFile("Second.txt")])
        pasteboard.clearContents()
        pasteboard.writeObjects([NSURL(string: "https://example.com")!])
        #expect(model.accept(pasteboard))
        func offered(_ names: String...) -> NSDragOperation { model.operations(for: model.items.filter { names.contains($0.name) }) }
        #expect(offered("Own.txt", "Second.txt").isSuperset(of: [.copy, .move]) && offered("Own.zip").contains(.move))
        #expect(offered("Own.txt", "example.com").contains(.move))
        #expect(offered("Received.jpg") == .copy, "jpy has the only one")
        #expect(offered("Received.jpg", "Own.txt") == .copy, "One answer for all of a drag, so the safe one")
        #expect(offered("example.com") == .copy)
        preferences.values.shelfOptions.alwaysCopies = true
        #expect(offered("Own.txt") == .copy)
        model.stop()
    }

    // MARK: After a move

    @Test func theShelfFollowsAFileThatMoved() async throws {
        let model = makeShelf(), file = try makeFile("Report.pdf"), album = folder.appending(path: "Album")
        try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
        model.add(files: [file, album])
        let ids = model.items.map(\.id)
        #expect(finder(takes: [file, album], offered: model.operations(for: model.items), into: target) == .move)
        model.draggedOut(Set(ids), operation: .move, asksFirst: true)
        let places = ["Report.pdf", "Album"].map { target.appending(path: $0).path }
        try await eventually("follows both") { self.places(model.items) == places }
        #expect(model.items.map(\.id) == ids && model.missing.isEmpty && model.undoable == nil)
        #expect(self.places(ShelfStore(folder: folder.appending(path: "store")).load()) == places, "Also after a restart")
        model.stop()
    }

    /// Finder can still ask about a file with the same name when the drag is over.
    @Test func aMoveThatComesLaterIsSeenToo() async throws {
        for keeps in [true, false] {
            let model = makeShelf(keeps: keeps), file = try makeFile("Report \(keeps).pdf"), place = target.appending(path: "Report \(keeps) 2.pdf")
            model.add(files: [file])
            model.draggedOut(Set(model.items.map(\.id)), operation: .move, asksFirst: true)
            #expect(path(file.lastPathComponent, on: model) == file.path, "Nothing has moved yet")
            try FileManager.default.moveItem(at: file, to: place)
            if keeps {
                try await eventually("follows") { places(model.items) == [place.path] }
            } else {
                try await eventually("lets go") { model.items.isEmpty }
            }
            #expect(FileManager.default.fileExists(atPath: place.path))
            model.clear()
            model.stop()
        }
    }

    /// Command takes it to another disk, and the Trash takes it away. The shelf has nothing left to show.
    @Test func whatIsNoLongerOnThisDiskLeaves() async throws {
        let model = makeShelf(), disk = try TinyDisk(), trash = folder.appending(path: ".Trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        for place in [disk.folder, trash] {
            let file = try makeFile("Report.pdf")
            model.add(files: [file])
            let operation = finder(takes: [file], offered: model.operations(for: model.items), into: place, holdsCommand: true)
            #expect(operation == .move && FileManager.default.fileExists(atPath: place.appending(path: "Report.pdf").path))
            model.draggedOut(Set(model.items.map(\.id)), operation: operation, asksFirst: true)
            try await eventually("lets go") { model.items.isEmpty }
        }
        model.stop()
    }

    /// A mail or a chat reads the file, and some say "moved" about it.
    @Test func anAppThatOnlyReadsLeavesTheOriginal() async throws {
        for keeps in [true, false] {
            let model = makeShelf(keeps: keeps), file = try makeFile("Attachment.pdf")
            model.add(files: [file])
            model.draggedOut(Set(model.items.map(\.id)), operation: .move, asksFirst: false)
            #expect(model.items.count == (keeps ? 1 : 0))
            model.setVisible(true)
            model.setVisible(false)
            #expect(try Data(contentsOf: file) == Data("Attachment.pdf".utf8))
            model.stop()
        }
    }

    /// Many apps save by putting a new file in the place of the old one, which looks like a file that leaves.
    @Test func aFileThatIsSavedAgainStays() async throws {
        let model = makeShelf(keeps: false), file = try makeFile("Letter.txt")
        model.add(files: [file])
        let id = try #require(model.items.first?.id)
        model.draggedOut([id], operation: .move, asksFirst: true)
        try Data("changed".utf8).write(to: file, options: .atomic)
        model.add(files: [try makeFile("Marker.txt")])
        model.draggedOut([model.items[0].id], operation: .move, asksFirst: true)
        try FileManager.default.moveItem(at: folder.appending(path: "Marker.txt"), to: target.appending(path: "Marker.txt"))
        try await eventually("the marker leaves") { model.items.count == 1 }
        #expect(model.items.first?.id == id && path("Letter.txt", on: model) == file.path)
        model.stop()
    }
}
