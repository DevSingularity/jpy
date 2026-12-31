import Foundation
import Testing
@testable import JPYKit

/// A second program that publishes its progress to macOS, as a browser does. It takes one order per line and ends with its input.
@MainActor private final class Publisher {
    private let process = Process()
    private let input = Pipe()
    private static let script = """
        ObjC.import('Foundation')
        function run(argv) {
          const progress = $.NSProgress.progressWithTotalUnitCount(-1)
          progress.kind = 'NSProgressKindFile'
          progress.setUserInfoObjectForKey(argv[1], 'NSProgressFileOperationKindKey')
          progress.setUserInfoObjectForKey($.NSURL.fileURLWithPath(argv[0]), 'NSProgressFileURLKey')
          progress.cancellable = true
          progress.publish
          const input = $.NSFileHandle.fileHandleWithStandardInput
          for (;;) {
            const data = input.availableData
            if (Number(data.length) === 0) return
            for (const line of ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, 4)).trim().split('\\n')) {
              const [order, done, total] = line.split(' ')
              if (order === 'at') { progress.totalUnitCount = Number(total); progress.completedUnitCount = Number(done) }
              if (order === 'name') progress.setUserInfoObjectForKey($.NSURL.fileURLWithPath(line.slice(5)), 'NSProgressFileURLKey')
              if (order === 'end') progress.unpublish
            }
          }
        }
        """

    init(_ file: URL, kind: Progress.FileOperationKind = .downloading) throws {
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", Self.script, file.path, kind.rawValue]
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    func say(_ order: String) { try? input.fileHandleForWriting.write(contentsOf: Data((order + "\n").utf8)) }
    func crash() { kill(process.processIdentifier, SIGKILL) }

    deinit { if process.isRunning { process.terminate() } }
}

@MainActor @Suite final class DownloadsTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-downloads-\(UUID().uuidString)")
    private let preferences = Preferences(defaults: nil)

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func makeShelf(canRead: @escaping @Sendable (URL) -> Bool = Downloads.canRead) -> ShelfModel {
        let model = ShelfModel(store: ShelfStore(folder: folder.appending(path: "store")), preferences: preferences, inbox: NotificationCenter(), downloads: Downloads(folder: folder, canRead: canRead))
        model.start()
        return model
    }

    @discardableResult
    private func finish(_ name: String) throws -> URL {
        let file = folder.appending(path: name)
        try Data(name.utf8).write(to: file)
        return file
    }

    // MARK: With a second program

    @Test func aDownloadIsFollowedUntilItsFileIsHere() async throws {
        preferences.values.shelfOptions.showsDownloads = true
        let model = makeShelf(), browser = try Publisher(folder.appending(path: "Unconfirmed 7.crdownload"))
        defer { model.stop() }
        try await eventually("is seen") { model.downloads.coming.count == 1 }
        #expect(model.downloads.coming.first?.name == "Download" && model.downloads.coming.first?.percent == nil)
        browser.say("name \(folder.path)/Holiday.zip.crdownload")
        browser.say("at 42 100")
        try await eventually("moves") { model.downloads.coming.first?.percent == 42 }
        #expect(model.downloads.coming.first?.name == "Holiday.zip" && model.downloads.coming.first?.canCancel == true)
        #expect(model.compact?.text == "42%" && model.compact?.progress == 0.42 && model.compact?.isLive == true)
        browser.say("at 100 100")
        browser.say("end")
        try await eventually("ends") { model.downloads.coming.isEmpty }
        #expect(model.items.isEmpty, "Chrome gives the file its name a moment later")
        try finish("Holiday.zip")
        try await eventually("the file is on the shelf") { model.items.map(\.name) == ["Holiday.zip"] }
        #expect(model.compact?.symbol == "checkmark.circle.fill" && model.compact?.progress == nil)
        try await eventually("the tick leaves") { model.compact == nil }
    }

    /// A browser that crashes, a line that breaks, and a click on Cancel.
    @Test func aDownloadThatDiesLeavesNothing() async throws {
        preferences.values.shelfOptions.showsDownloads = true
        let model = makeShelf(), names = ["crashes.zip", "breaks.zip", "cancelled.zip"]
        defer { model.stop() }
        let browsers = try names.map { try Publisher(folder.appending(path: $0)) }
        browsers.forEach { $0.say("at 30 100") }
        try await eventually("all run") { model.downloads.coming.compactMap(\.percent) == [30, 30, 30] }
        // Firefox makes the file first and fills it at the end.
        for name in names { try finish(name) }
        browsers[0].crash()
        browsers[1].say("end")
        try await eventually("two are gone") { model.downloads.coming.map(\.name) == ["cancelled.zip"] }
        let last = try #require(model.downloads.coming.first)
        model.downloads.cancel(last.id)
        browsers[2].say("end")
        try await eventually("and the last") { model.downloads.coming.isEmpty }
        #expect(model.compact == nil && model.items.isEmpty)
    }

    @Test func aCopyIsNoDownloadAndASizeCanBeUnknown() async throws {
        preferences.values.shelfOptions.showsDownloads = true
        let model = makeShelf()
        defer { model.stop() }
        let finder = try Publisher(folder.appending(path: "copy.zip"), kind: .copying), browser = try Publisher(folder.appending(path: "stream.bin"))
        finder.say("at 10 100")
        browser.say("at 5000000 -1")
        try await eventually("counts") { model.downloads.coming.first?.amount == Int64(5_000_000).formatted(.byteCount(style: .file)) }
        #expect(model.downloads.coming.map(\.name) == ["stream.bin"] && model.compact?.progress == nil)
        try finish("stream.bin")
        browser.say("end")
        try await eventually("arrives") { model.items.map(\.name) == ["stream.bin"] }
    }

    // MARK: Switched on and off

    @Test func nothingLooksAtTheFolderUntilSwitchedOn() async throws {
        final class Looks: @unchecked Sendable { var count = 0 }
        let looks = Looks(), model = makeShelf { _ in looks.count += 1; return true }
        model.setVisible(true)
        try finish("early.zip")
        #expect(!model.downloads.arrived(folder.appending(path: "early.zip")) && looks.count == 0 && !model.downloads.isFollowing)
        preferences.values.shelfOptions.showsDownloads = true
        try await eventually("follows") { model.downloads.isFollowing }
        #expect(looks.count == 1)
        model.downloads.arrived(folder.appending(path: "early.zip"))
        model.add(files: [try finish("Mine.txt")])
        #expect(model.items.count == 2)
        preferences.values.shelfOptions.showsDownloads = false
        try await eventually("off again") { !model.downloads.isFollowing }
        #expect(model.items.map(\.name) == ["Mine.txt"] && model.compact == nil, "Only what the person put there stays")
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "early.zip").path))
        model.stop()
    }

    @Test func aRefusalIsShownAndCanBeTakenBack() async throws {
        final class Door: @unchecked Sendable { var isOpen = false }
        let door = Door()
        preferences.values.shelfOptions.showsDownloads = true
        let model = makeShelf { _ in door.isOpen }
        defer { model.stop() }
        try await eventually("refused") { model.downloads.isRefused }
        #expect(!model.downloads.isFollowing && model.compact == nil)
        door.isOpen = true
        model.setVisible(true)
        try await eventually("allowed by now") { model.downloads.isFollowing && !model.downloads.isRefused }
    }

    // MARK: On the shelf

    @Test func onlyTheLastFewStayAndTheOnesOfThePersonAreLeftAlone() async throws {
        preferences.values.shelfOptions.showsDownloads = true
        let model = makeShelf()
        try await eventually("follows") { model.downloads.isFollowing }
        let own = try finish("0.zip")
        model.add(files: [own])
        for number in 0...6 { #expect(model.downloads.arrived(try finish("\(number).zip"))) }
        #expect(model.items.map(\.name) == ["6.zip", "5.zip", "4.zip", "3.zip", "0.zip"])
        #expect(model.undoable == nil, "Nobody removed anything")
        // Thrown away in Finder, a download leaves no hole. What the person put here says that it is missing.
        for name in ["5.zip", "0.zip"] { try FileManager.default.removeItem(at: folder.appending(path: name)) }
        await model.locateFiles()
        #expect(model.items.map(\.name) == ["6.zip", "4.zip", "3.zip", "0.zip"] && model.missing.count == 1)
        model.stop()
        let next = makeShelf()
        next.downloads.arrived(try finish("7.zip"))
        try await eventually("follows") { next.downloads.isFollowing }
        for number in 7...8 { next.downloads.arrived(try finish("\(number).zip")) }
        #expect(next.items.map(\.name) == ["8.zip", "7.zip", "6.zip", "4.zip", "0.zip"], "Still known after a restart")
        next.stop()
    }

    /// Any program on this Mac can announce a file.
    @Test func onlyARealFileInTheFolderCounts() async throws {
        preferences.values.shelfOptions.showsDownloads = true
        let model = makeShelf()
        defer { model.stop() }
        try await eventually("follows") { model.downloads.isFollowing }
        try FileManager.default.createDirectory(at: folder.appending(path: "deep"), withIntermediateDirectories: true)
        for name in ["deep/a.zip", ".hidden", "half.zip.crdownload"] { #expect(!model.downloads.arrived(try finish(name)), "\(name)") }
        try Data().write(to: folder.appending(path: "empty.zip"))
        for path in ["empty.zip", "never.zip", "../\(folder.lastPathComponent)/deep/a.zip"] { #expect(!model.downloads.arrived(folder.appending(path: path)), "\(path)") }
        #expect(!model.downloads.arrived(URL(filePath: "/etc/hosts")) && model.items.isEmpty)
    }

    @Test func namesFromOutsideAreTamed() {
        #expect(Download.name(of: URL(filePath: "/d/Report.pdf.part")) == "Report.pdf")
        #expect(Download.name(of: URL(filePath: "/d/Unconfirmed 12.pdf")) == "Unconfirmed 12.pdf")
        #expect(Download.name(of: URL(filePath: "/d/a\u{202E}fdp.exe\nb")).unicodeScalars.allSatisfy { $0 != "\u{202E}" && $0 != "\n" })
        #expect(Download.name(of: URL(filePath: "/d/" + String(repeating: "x", count: 5000))).count <= 60)
        #expect(Download.name(of: nil) == "Download")
    }

    @Test func severalAreOneNumber() {
        let downloads = Downloads(folder: folder)
        downloads.loadDemo([Download(id: UUID(), name: "a", percent: 20, amount: "20%"), Download(id: UUID(), name: "b", percent: 71, amount: "71%"), Download(id: UUID(), name: "c", amount: "3 MB")])
        #expect(downloads.compact?.text == "45%" && downloads.compact?.spokenText == "3 downloads, 45%")
    }
}
