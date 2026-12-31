import Foundation
import Testing
@testable import JPYKit

/// Other programs save what they are doing in a folder. Here that folder is a temporary one.
@Suite struct ScriptProgressTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-progress-\(UUID())", directoryHint: .isDirectory)

    private func save(_ fields: String, as name: String = "build", age: TimeInterval = 0) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(name).json")
        try Data("{\"card\":1\(fields.isEmpty ? "" : ",")\(fields)}".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date.now - age], ofItemAtPath: file.path)
    }

    private func names() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    private func entry(_ fields: String, as name: String = "build", created: Date, saved: Date) throws -> ProgramProgress {
        try #require(ProgramProgress(id: "\(name).json", data: Data("{\"card\":1,\(fields)}".utf8), created: created, saved: saved))
    }

    @Test func aFileSaysHowFarAProgramIs() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try save(#""title":"Build","progress":0.64"#)
        try save(#""done":true"#, as: "copy")
        try save(#""failed":true,"done":true"#, as: "tests")
        let found = Dictionary(uniqueKeysWithValues: ProgressFiles.read(folder).map { ($0.id, $0) })
        #expect(found["build.json"]?.title == "Build" && found["build.json"]?.percent == "64%" && found["build.json"]?.state == .running)
        #expect(found["copy.json"]?.title == "copy" && found["copy.json"]?.state == .done)
        #expect(found["tests.json"]?.state == .failed)
    }

    @Test func everythingHasAnEnd() throws {
        let saved = Date(timeIntervalSince1970: 1_800_000_000)
        func life(_ fields: String) throws -> TimeInterval { try entry(fields, created: saved, saved: saved).ends.timeIntervalSince(saved) }
        #expect(try life(#""progress":0.1"#) == 3600)
        #expect(try life(#""ends":1800000060"#) == 60)
        #expect(try life(#""ends":"2027-01-15T08:02:00Z""#) == 120)
        #expect(try life(#""ends":"soon""#) == 3600)
        #expect(try life(#""ends":1.8e300"#) == 86_400)
        #expect(try life(#""ends":1800000060,"done":true"#) == 600)
    }

    @Test func whatIsOverIsTakenAwayAndTheRestIsLeftAlone() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try save(#""progress":0.5"#, as: "died", age: 3700)
        try save(#""ends":\#(Int(Date.now.timeIntervalSince1970) - 5)"#, as: "late")
        try save(#""done":true"#, as: "done", age: 700)
        try save("", as: "future", age: -7200)
        try save("", as: "fresh")
        try Data("mine".utf8).write(to: folder.appending(path: "keep.txt"))
        #expect(ProgressFiles.read(folder).map(\.id) == ["fresh.json"])
        #expect(names() == ["fresh.json", "future.json", "keep.txt"])
        ProgressFiles.close(folder)
        #expect(names() == ["keep.txt"])
    }

    @Test func onlySmallFilesOfItsOwnAreRead() throws {
        let outside = FileManager.default.temporaryDirectory.appending(path: "jpy-outside-\(UUID())", directoryHint: .isDirectory)
        defer { [folder, outside].forEach { try? FileManager.default.removeItem(at: $0) } }
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let secret = outside.appending(path: "secret.json")
        try Data(#"{"card":1,"title":"Secret"}"#.utf8).write(to: secret)
        try save("")
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "link.json"), withDestinationURL: secret)
        #expect(mkfifo(folder.appending(path: "pipe.json").path, 0o600) == 0)
        try FileManager.default.createDirectory(at: folder.appending(path: "folder.json"), withIntermediateDirectories: false)
        try Data(#"{"card":1,"title":"\#(String(repeating: "a", count: 20_000))"}"#.utf8).write(to: folder.appending(path: "large.json"))
        try Data(#"{"title":"No card"}"#.utf8).write(to: folder.appending(path: "other.json"))
        #expect(ProgressFiles.read(folder).map(\.id) == ["build.json"])

        for index in 0..<40 { try save("", as: "many-\(index)") }
        #expect(ProgressFiles.read(folder).count == ProgressFiles.countLimit)

        // The folder itself can be a link too.
        let link = outside.appending(path: "live")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        #expect(ProgressFiles.read(link).isEmpty)
        ProgressFiles.close(link)
        #expect(names().contains("build.json"))
    }

    @Test @MainActor func timeCountsFromTheStartHoweverTheFileIsWritten() throws {
        let progress = ProgressFolder(folder: folder), start = Date(timeIntervalSince1970: 1_800_000_000)
        progress.take([try entry(#""progress":0.1"#, created: start, saved: start)], now: start)
        // A new file under the same name.
        progress.take([try entry(#""progress":0.9"#, created: start + 60, saved: start + 60)], now: start + 60)
        #expect(progress.entries.first?.seconds(at: start + 65) == 65)
        progress.take([try entry(#""done":true"#, created: start + 90, saved: start + 90)], now: start + 91)
        #expect(progress.entries.first?.seconds(at: start + 500) == 90 && progress.justOver?.state == .done)
        // The next run, written into the same file.
        progress.take([try entry(#""progress":0.1"#, created: start, saved: start + 200)], now: start + 200)
        #expect(progress.entries.first?.seconds(at: start + 210) == 10 && progress.justOver == nil)
    }

    /// On a busy Mac jpy hears of it later. The moment counts from then, or nobody would see the cross.
    @Test @MainActor func aLateNoticeIsStillNews() throws {
        let progress = ProgressFolder(folder: folder), start = Date(timeIntervalSince1970: 1_800_000_000)
        progress.take([try entry(#""progress":0.1"#, created: start, saved: start)], now: start)
        let failed = try entry(#""failed":true"#, created: start, saved: start + 10)
        progress.take([failed], now: start + 30)
        #expect(progress.justOver?.state == .failed && progress.newsEnds == start + 36)
        // Another look at the same file does not make it longer.
        progress.take([failed], now: start + 33)
        #expect(progress.newsEnds == start + 36)
    }

    @Test @MainActor func theCrossGoesByItself() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let progress = ProgressFolder(folder: folder, moment: 0.1)
        defer { progress.rest() }
        try save(#""failed":true"#)
        progress.follow()
        try await eventually("it was news, and is not any more") { progress.newsEnds > .distantPast && progress.justOver == nil }
        #expect(progress.entries.map(\.state) == [.failed])
    }

    @Test @MainActor func whatEndedLongAgoIsNoNews() throws {
        let progress = ProgressFolder(folder: folder), now = Date(timeIntervalSince1970: 1_800_000_000)
        progress.take([try entry(#""failed":true"#, created: now - 90, saved: now - 60)], now: now)
        #expect(progress.justOver == nil && progress.entries.count == 1)
    }

    /// The real folder watch. The moment is long here, so a busy Mac cannot miss it.
    @Test @MainActor func theClosedNotchFollowsAProgram() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let preferences = Preferences(defaults: nil)
        preferences.values.compactOrder = [.script]
        let model = ScriptModel(preferences: preferences, runner: ScriptRunner(), progress: ProgressFolder(folder: folder, moment: 3600))
        defer { model.stop() }
        model.start()
        #expect(names().isEmpty && !FileManager.default.fileExists(atPath: folder.path), "Off until it is switched on.")
        #expect(model.setShowsProgress(true))
        try save(#""title":"Build","progress":0.64"#)
        try await eventually("the closed notch says how far it is") { model.compact?.text == "64%" }
        #expect(model.compact?.leading == "Build" && model.compact?.progress == 0.64 && model.compact?.isLive == true)
        #expect(model.panes(.half) == [.progress])

        try save(#""title":"Build","failed":true"#)
        try await eventually("a cross") { model.compact?.symbol == "xmark.circle.fill" }
        #expect(model.compact?.text == "Build")
        #expect(model.progress.entries.map(\.state) == [.failed])

        try #require(model.progress.entries.first.map(model.progress.remove) != nil)
        #expect(names().isEmpty && model.panes(.half).isEmpty)
        try save(#""title":"Copy""#)
        try await eventually("another one") { model.panes(.half) == [.progress] }
        preferences.values.reset(.script)
        try await eventually("a reset takes it all away") { model.panes(.half).isEmpty }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    /// The function people copy, with a program that works, one that fails and a folder with an odd name.
    @Test func theShellFunctionReportsStartEndAndExitStatus() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "jpy-home-\(UUID())", directoryHint: .isDirectory)
        let live = home.appending(path: "Library/Application Support/jpy/live"), work = home.appending(path: #"we"ird \ $(x)"#)
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let runner = ScriptRunner(timeout: .seconds(3600), environment: ["HOME": home.path, "WORK": work.path, "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"])
        func run(_ line: String) async throws -> ScriptOutput { try #require(await runner.run(ProgressFiles.shellFunction + "\ncd \"$WORK\"\n" + line)) }

        #expect(try await run("jpylive print hi").text == "hi", "Without the folder it only runs the command.")
        #expect(!FileManager.default.fileExists(atPath: live.path))
        try FileManager.default.createDirectory(at: live, withIntermediateDirectories: true)

        let output = try await run(#"jpylive sh -c 'cat "$HOME/Library/Application Support/jpy/live/"*.json'"#)
        // While it runs, it prints its own file.
        let running = try #require(ProgramProgress(id: "x.json", data: Data(output.text.utf8), created: .now, saved: .now))
        #expect(running.state == .running && running.title == "sh" && running.card.rows == [.init(label: "Folder", value: "weird x")])
        #expect(ProgressFiles.read(live).map(\.state) == [.done])
        ProgressFiles.read(live).forEach { ProgressFiles.remove($0.id, in: live) }

        #expect(try await run("jpylive sh -c 'exit 3'; print $?").text == "3")
        let failed = try #require(ProgressFiles.read(live).first)
        #expect(failed.state == .failed && failed.card.value == "Exit 3" && failed.title == "sh")
    }
}
