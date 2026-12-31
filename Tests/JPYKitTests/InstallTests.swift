import AppKit
import Testing
@testable import JPYKit

/// Works in a temporary folder that stands in for Applications, the Trash and the person's Library.
@MainActor @Suite final class InstallTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "jpy-install-\(UUID())", directoryHint: .isDirectory)
    private var applications: URL { root.appending(path: "Applications", directoryHint: .isDirectory) }
    private var trash: URL { root.appending(path: "Trash", directoryHint: .isDirectory) }
    private var installed: URL { applications.appending(path: "jpy.app") }

    init() throws {
        for folder in [applications, trash] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    private func app(_ version: String, at folder: URL, id: String = "dev.devsingularity.jpy") throws -> URL {
        let app = folder.appending(path: "jpy.app", directoryHint: .isDirectory)
        let contents = app.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListEncoder().encode(["CFBundleIdentifier": id, "CFBundleShortVersionString": version]).write(to: contents.appending(path: "Info.plist"))
        return app
    }

    private func installer(_ version: String) throws -> AppInstaller {
        let source = try app(version, at: root.appending(path: "Image"))
        return AppInstaller(source: source, applications: applications) { [trash] old in
            let place = trash.appending(path: old.lastPathComponent)
            try FileManager.default.moveItem(at: old, to: place)
            return place
        }
    }

    private func version(of app: URL) throws -> String? {
        let data = try Data(contentsOf: app.appending(path: "Contents/Info.plist"))
        return try PropertyListDecoder().decode([String: String].self, from: data)["CFBundleShortVersionString"]
    }

    private func names(in folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path) }

    // MARK: Moving

    @Test func knowsATemporaryPlace() {
        #expect(AppInstaller.isTemporary(URL(filePath: "/private/var/folders/x/T/AppTranslocation/1/d/jpy.app")))
        #expect(!AppInstaller.isTemporary(root.appending(path: "jpy.app")))
        #expect(!AppInstaller.isTemporary(URL(filePath: "/usr/bin")))
    }

    @Test func copiesTogetherWithTheDownloadMark() throws {
        let installer = try installer("0.2")
        let mark = "0081;0;Safari;", path = "Contents/Info.plist"
        #expect(setxattr(installer.source.appending(path: path).path, "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0)
        #expect(installer.plan == .copy)
        try installer.install(.copy)
        #expect(try version(of: installed) == "0.2")
        for app in [installer.source, installed] { #expect(self.mark(app.appending(path: path)) != nil) }
        #expect(self.mark(installed.appending(path: path)) == self.mark(installer.source.appending(path: path)))
        #expect(try names(in: applications) == ["jpy.app"])
    }

    private func mark(_ file: URL) -> Data? {
        var data = Data(count: 256)
        let count = data.withUnsafeMutableBytes { getxattr(file.path, "com.apple.quarantine", $0.baseAddress, 256, 0, 0) }
        return count < 0 ? nil : data.prefix(count)
    }

    @Test func anOlderCopyGoesToTheTrash() throws {
        try app("0.1", at: applications)
        let installer = try installer("0.2")
        let plan = installer.plan
        #expect(plan == .replace(try #require(AppVersion("0.1"))))
        try installer.install(plan)
        #expect(try version(of: installed) == "0.2")
        #expect(try version(of: trash.appending(path: "jpy.app")) == "0.1")
    }

    @Test(arguments: ["0.2", "0.3", "nightly"])
    func neverReplacesANewerOrUnknownCopy(_ there: String) throws {
        try app(there, at: applications)
        let installer = try installer("0.2")
        #expect(installer.plan == .openInstalled(AppVersion(there)))
        #expect(throws: (any Error).self) { try installer.install(.replace(AppVersion("0.1")!)) }
        #expect(throws: (any Error).self) { try installer.install(.copy) }
        #expect(try version(of: installed) == there)
        #expect(try names(in: trash).isEmpty)
    }

    @Test func leavesSomethingElseAlone() throws {
        try app("0.1", at: applications, id: "com.example.other")
        #expect(try installer("0.2").plan == .blocked)
    }

    @Test func aFailureLeavesTheOldCopy() throws {
        try app("0.1", at: applications)
        var installer = try installer("0.2")
        installer.moveToTrash = { _ in throw CocoaError(.fileWriteNoPermission) }
        #expect(throws: (any Error).self) { try installer.install(installer.plan) }
        #expect(try version(of: installed) == "0.1")
        #expect(try names(in: applications) == ["jpy.app"])
    }

    @Test func theOldCopyComesBackWhenTheNewOneCannotTakeItsPlace() throws {
        try app("0.1", at: applications)
        var installer = try installer("0.2")
        installer.moveToTrash = { [applications, trash] old in
            let place = trash.appending(path: old.lastPathComponent)
            try FileManager.default.moveItem(at: old, to: place)
            for name in try FileManager.default.contentsOfDirectory(atPath: applications.path) { try FileManager.default.removeItem(at: applications.appending(path: name)) }
            return place
        }
        #expect(throws: (any Error).self) { try installer.install(installer.plan) }
        #expect(try version(of: installed) == "0.1")
        #expect(try names(in: trash).isEmpty)
    }

    @Test func asksOnceForEachVersion() {
        #expect(InstallOffer.isDue(isTemporary: true, version: "0.2", asked: nil))
        #expect(InstallOffer.isDue(isTemporary: true, version: "0.2", asked: "0.1"))
        #expect(!InstallOffer.isDue(isTemporary: true, version: "0.2", asked: "0.2"))
        #expect(!InstallOffer.isDue(isTemporary: false, version: "0.2", asked: nil))
        #expect(InstallOffer.words(for: .blocked).yes == nil)
    }

    // MARK: Two copies

    @Test func theFirstCopyStays() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let old = SingleInstance.Copy(pid: 900, started: start), new = SingleInstance.Copy(pid: 20, started: start + 5)
        #expect(SingleInstance.first(new, among: [old, new]) == old)
        #expect(SingleInstance.first(old, among: [old, new]) == nil)
        #expect(SingleInstance.first(new, among: [old, new], takingOverFrom: 900) == nil)
        let twin = SingleInstance.Copy(pid: 21, started: start + 5)
        #expect(SingleInstance.first(new, among: [new, twin]) == nil)
        #expect(SingleInstance.first(twin, among: [new, twin]) == new)
        #expect(SingleInstance.replacedPid(["jpy", "--takes-over", "42"]) == 42)
        #expect(SingleInstance.replacedPid(["jpy", "--takes-over"]) == nil)
    }

    @Test(arguments: [("0.1.0", "0.2.0", true), ("0.2.0-beta.1", "0.2.0", true), ("0.2.0", "0.2.0", false), ("0.3.0", "0.2.0", false)])
    func aNewerCopyTakesThePlaceOfAnOlderOne(open: String, starting: String, replaces: Bool) {
        let defaults = MemoryDefaults()
        var log: [String] = []
        /// Saves a moment after it was asked, as the real one does.
        func copy(staysOpen: Bool = false) -> SingleInstance.Other {
            var left = 3
            return .init { log.append("quit") } isGone: {
                left -= 1
                if left == 0, !staysOpen { log.append("saved") }
                return left <= 0 && !staysOpen
            }
        }
        let version = AppVersion(starting)
        func start(_ others: [pid_t: SingleInstance.Other]) { SingleInstance.replaceOlder(with: version, defaults: defaults, patience: 9, pause: {}) { others[$0] } }

        start([900: copy()])
        #expect(log.isEmpty, "It did not say its version")
        SingleInstance.remember(pid: 900, version: AppVersion(open), in: defaults)
        start([901: copy()])
        #expect(log.isEmpty, "The one that said it is gone")
        start([901: copy(), 900: copy()])
        #expect(log == (replaces ? ["quit", "saved"] : []))
        log = []
        start([900: copy(staysOpen: true)])
        #expect(log == (replaces ? ["quit"] : []))
    }

    // MARK: Lost access

    @Test func tellsAForgottenAnswerFromANo() {
        #expect(AccessMemory.remembered(nil, build: "a", isTrusted: true) == "a")
        #expect(AccessMemory.remembered("a", build: "b", isTrusted: false) == "a")
        #expect(AccessMemory.remembered("a", build: "a", isTrusted: false) == nil)
        #expect(AccessMemory.remembered(nil, build: "b", isTrusted: false) == nil)

        let defaults = MemoryDefaults()
        let memory = AccessMemory()
        memory.refresh(defaults: defaults, build: "a", isTrusted: true)
        #expect(!memory.isForgotten)
        memory.refresh(defaults: defaults, build: "b", isTrusted: false)
        #expect(memory.isForgotten)
        memory.refresh(defaults: defaults, build: "b", isTrusted: true)
        #expect(!memory.isForgotten)
    }

    /// macOS keeps the permission as long as this text stays the same.
    @Test func readsWhatMacOSRemembersAboutAnApp() throws {
        let finder = try #require(AccessMemory.requirement(of: URL(filePath: "/System/Library/CoreServices/Finder.app")))
        #expect(finder.contains("com.apple.finder") && !finder.contains("cdhash"))
        #expect(AccessMemory.requirement(of: URL(filePath: "/nowhere.app")) == nil)
    }

    /// Seen by the owner: the switch was on for an older jpy, and jpy only asked for it again.
    @Test func saysWhatToDoWhenTheSwitchIsOnAndDoesNotHelp() {
        let values = PreferenceValues()
        #expect(!WelcomePermission.accessibility.reason(for: values).contains("again"))
        #expect(WelcomePermission.accessibility.reason(for: values, status: .denied) == AppAccess.system.howTo)
        #expect(WelcomePermission.calendar.reason(for: values, status: .denied) == WelcomePermission.calendar.reason(for: values))
        for (minor, remove) in [(0, "Remove it there"), (3, "Remove it first")] {
            #expect(AppAccess(version: .init(majorVersion: 27, minorVersion: minor, patchVersion: 0)).howTo.contains(remove))
        }
    }

    // MARK: Leaving

    private func eraser(_ folders: [URL], secrets: any SecretStore, log: @escaping (String) -> Void, loginFails: Bool = false) -> AppEraser {
        AppEraser(folders: folders, secrets: secrets) {
            log("login")
            if loginFails { throw CocoaError(.userCancelled) }
        } clearDefaults: { log("defaults") }
    }

    @Test func erasesEverything() throws {
        let data = root.appending(path: "Library/jpy")
        try FileManager.default.createDirectory(at: data.appending(path: "clipboard"), withIntermediateDirectories: true)
        // A link inside must not lead out of the folder.
        let outside = root.appending(path: "keep.txt")
        try Data("mine".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(at: data.appending(path: "link"), withDestinationURL: outside)
        let secrets = MemorySecretStore([.todoist: "a", .linear: "b"])
        var log: [String] = []
        let left = eraser([data, root.appending(path: "Library/never-made")], secrets: secrets) { log.append($0) }.erase()
        #expect(left.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: data.path))
        #expect(try Data(contentsOf: outside) == Data("mine".utf8))
        #expect(ConnectorID.allCases.allSatisfy { secrets.secret(for: $0) == nil })
        #expect(log == ["login", "defaults"])
    }

    @Test func takesItsLinesOutOfOtherToolsFirst() throws {
        let data = root.appending(path: "Library/jpy"), home = root.appending(path: "tool")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let helper = AgentHelper(folder: data.appending(path: "agents"))
        let files = ["good.json", "odd.json", "own.json"].map {
            AgentHookFile(url: home.appending(path: $0), hooks: AgentHooks(tool: .claude, command: helper.command(for: .claude), hearsInterrupts: true))
        }
        let own = Data(#"{ "model": "x" }"#.utf8), odd = Data(#"{ broken \#(helper.script.path)"#.utf8)
        try own.write(to: files[0].url)
        try odd.write(to: files[1].url)
        try own.write(to: files[2].url)
        try helper.install()
        try files[0].add()

        var eraser = eraser([data], secrets: MemorySecretStore([:])) { _ in }
        eraser.removeHooks = { helper.removeLines(from: files) }
        #expect(eraser.erase() == ["jpy’s lines in \(files[1].url.path)"])
        #expect(try files.map { try Data(contentsOf: $0.url) } == [own, odd, own])
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path).sorted() == ["good.json", "odd.json", "own.json"])
        #expect(!FileManager.default.fileExists(atPath: data.path))
    }

    /// jpy still runs while it says what is left, and a check for updates can end just then.
    @Test func takesAlsoWhatWasSavedWhileItSpoke() throws {
        let data = root.appending(path: "Library/jpy")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        var saved = true, told: [String] = []
        AppEraser(folders: [data], secrets: LockedSecrets(), removeLoginItem: {}, clearDefaults: { saved = false }).erase { left in
            told = left
            saved = true
            try? FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        }
        #expect(told.count == 1 && !saved)
        #expect(!FileManager.default.fileExists(atPath: data.path))
    }

    @Test func namesWhatIsLeftAndCarriesOn() {
        var log: [String] = []
        let left = eraser([], secrets: LockedSecrets(), log: { log.append($0) }, loginFails: true).erase()
        #expect(left.count == 2)
        #expect(left.first?.contains("Todoist") == true)
        #expect(log.last == "defaults")
    }
}

private struct LockedSecrets: SecretStore {
    func secret(for connector: ConnectorID) -> String? { nil }
    func setSecret(_ secret: String?, for connector: ConnectorID) throws { throw KeychainError(status: -25308) }
}

@MainActor @Suite struct QuitWaitTests {
    @Test func quitsOnceEverythingArrived() async throws {
        let wait = QuitWait()
        var answers: [Bool] = []
        // Quit pressed twice still gives one answer.
        for _ in 0..<2 { wait.begin { await Task.yield() } answer: { answers.append($0) } }
        try await eventually("the answer") { !answers.isEmpty }
        #expect(answers == [true] && !wait.callOff())
    }

    @Test func openingJpyAgainCallsItOff() async {
        let wait = QuitWait()
        var answers: [Bool] = [], arrive: CheckedContinuation<Void, Never>?
        wait.begin { await withCheckedContinuation { arrive = $0 } } answer: { answers.append($0) }
        while arrive == nil { await Task.yield() }
        #expect(wait.callOff())
        arrive?.resume()
        for _ in 0..<20 { await Task.yield() }
        #expect(answers == [false])
    }

    /// Quit, open jpy, and quit again. The first wait must not cut the second one short.
    @Test func aWaitThatWasCalledOffEndsNoLaterOne() async throws {
        let wait = QuitWait()
        var answers: [String] = [], arrivals: [CheckedContinuation<Void, Never>] = []
        func quit(_ name: String) { wait.begin { await withCheckedContinuation { arrivals.append($0) } } answer: { answers.append("\(name) \($0)") } }
        quit("first")
        try await eventually("the first waits") { arrivals.count == 1 }
        wait.callOff()
        quit("second")
        try await eventually("the second waits") { arrivals.count == 2 }
        arrivals[0].resume()
        for _ in 0..<20 { await Task.yield() }
        #expect(answers == ["first false"])
        arrivals[1].resume()
        try await eventually("the second ends") { answers.count == 2 }
        #expect(answers.last == "second true")
    }

    @Test func nothingCallsAShutdownOff() async throws {
        let wait = QuitWait()
        var answers: [Bool] = []
        wait.begin(isFinal: true) { await Task.yield() } answer: { answers.append($0) }
        #expect(!wait.callOff() && answers.isEmpty)
        try await eventually("the answer") { !answers.isEmpty }
        #expect(answers == [true])
    }
}

@MainActor @Suite struct QuitReasonTests {
    init() { TestWindows.refusesOtherProcesses }

    private func quit(_ reason: OSType?) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor.appleEvent(withEventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication), targetDescriptor: nil,
                                                      returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let reason { event.setAttribute(NSAppleEventDescriptor(enumCode: reason), forKeyword: AEKeyword(kAEQuitReason)) }
        return event
    }

    /// macOS asks no app that has a question open, and calls the shutdown off instead.
    @Test(arguments: [kAELogOut, kAEReallyLogOut, kAERestart, kAEShowRestartDialog, kAEShutDown, kAEShowShutdownDialog] as [OSType])
    func anOpenQuestionHoldsUpNoShutdown(reason: OSType) {
        let window = NSWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        QuitReason.clearTheWay(for: quit(reason), windows: [window])
        #expect(!window.preventsApplicationTerminationWhenModal && QuitReason.endsSession(quit(reason)))
    }

    @Test func anOrdinaryQuitWaitsForTheQuestion() {
        let window = NSWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        for event in [quit(nil), quit(OSType(kAEQuitAll)), nil] {
            QuitReason.clearTheWay(for: event, windows: [window])
            #expect(window.preventsApplicationTerminationWhenModal && !QuitReason.endsSession(event))
        }
    }
}
