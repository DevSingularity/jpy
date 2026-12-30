import AppKit
import Testing
@testable import JPYKit

@Suite struct CaptureOptionsTests {
    @Test func savedOptionsStillLoad() throws {
        let old = Data(#"{"captureOptions":{"joinsLines":true,"destination":"shelf"}}"#.utf8)
        let options = Preferences.decode(old).captureOptions
        #expect(options.joinsLines && options.destination == .shelf)
        #expect(options.kept == 10 && options.format == .png && options.actions == CaptureAction.allCases)
        #expect(Preferences.decode(Data(#"{"timerSound":false}"#.utf8)).captureOptions == CaptureOptions())
    }

    @Test func everyOptionSurvivesSaving() throws {
        var values = PreferenceValues()
        values.captureOptions = CaptureOptions(actions: [.screen, .text], joinsLines: true, hasSound: false, destination: .folder, folder: "/tmp/a", format: .jpeg, kept: 5,
                                               includesPointer: true, delay: 5, shortcuts: [.text: HotKey(keyCode: 17, modifiers: [.command, .shift])])
        #expect(Preferences.decode(Preferences.encode(values)).captureOptions == values.captureOptions)
    }

    @Test func oneActionAlwaysStays() {
        var options = CaptureOptions()
        CaptureAction.allCases.forEach { options.set($0, shown: false) }
        #expect(options.actions == [.screen])
        options.set(.text, shown: true)
        #expect(options.actions == [.text, .screen])
    }

    @Test func theDelayGoesRound() {
        var options = CaptureOptions()
        let seen = (0..<4).map { _ in options.nextDelay(); return options.delay }
        #expect(seen == [3, 5, 10, 0])
    }

    @Test func asksTheToolForTheRightPicture() {
        let display = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        func arguments(_ action: CaptureAction, _ options: CaptureOptions = .init()) -> [String] { SystemCaptureTool.arguments(for: action, options: options, display: display) }
        #expect(arguments(.text) == ["-t", "png", "-i"])
        #expect(arguments(.window) == ["-t", "png", "-i", "-W"])
        #expect(arguments(.screen) == ["-t", "png", "-R", "-1920,0,1920,1080"])
        let other = CaptureOptions(hasSound: false, format: .jpeg, includesPointer: true)
        #expect(arguments(.screen, other) == ["-x", "-t", "jpg", "-C", "-R", "-1920,0,1920,1080"])
        // Text needs a sharp picture, whatever pictures are saved as.
        #expect(arguments(.text, other) == ["-x", "-t", "png", "-i"])
    }

    @Test func shortensForTheNotch() {
        #expect(CaptureModel.firstWords("Short\ntext") == "Short text")
        #expect(CaptureModel.firstWords("Third quarter review of revenue") == "Third quarter review…")
        #expect(CaptureModel.firstWords("https://example.com/menu/today") == "https://example.com/…")
    }
}

@Suite struct CaptureStoreTests {
    private let store = CaptureStore(folder: .temporaryDirectory.appending(path: "captures-\(UUID().uuidString)"))

    @Test func keepsTheNewestAndNeverReplaces() throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        #expect(store.load().isEmpty)
        let date = Date(timeIntervalSince1970: 1_788_279_600)
        for index in 0..<3 { try store.add(Data([UInt8(index)]), format: .png, at: date) }
        #expect(Set(store.load().map(\.name)).count == 3)
        store.prune(to: 1)
        #expect(try store.load().map { try Data(contentsOf: $0.url) } == [Data([2])])
    }

    @Test func namesSortByTime() {
        #expect(CaptureStore.name(at: Date(timeIntervalSince1970: 1_788_279_600), timeZone: .gmt) == "Capture 2026-09-01 at 16.20.00")
    }
}

/// Hands over a drawn picture instead of the screen.
private final class FakeTool: CaptureTaking, @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [CaptureAction] = []
    private let outcome: @Sendable () -> CaptureOutcome

    init(_ outcome: @escaping @Sendable () -> CaptureOutcome) { self.outcome = outcome }

    var actions: [CaptureAction] { lock.withLock { asked } }

    func take(_ action: CaptureAction, options: CaptureOptions) async -> CaptureOutcome {
        lock.withLock { asked.append(action) }
        return outcome()
    }
}

@MainActor @Suite struct CaptureModelTests {
    private let preferences = Preferences(defaults: nil)
    private let pasteboard = NSPasteboard.withUniqueName()
    private let store = CaptureStore(folder: .temporaryDirectory.appending(path: "captures-\(UUID().uuidString)"))

    private func makeModel(_ tool: FakeTool, access: CaptureAccess = .init(isGranted: { true }, ask: {}), inbox: NotificationCenter = .init(),
                           pause: @escaping (Duration) async throws -> Void = { _ in }) -> CaptureModel {
        CaptureModel(preferences: preferences, tool: tool, access: access, store: store, pasteboard: pasteboard, inbox: inbox, pause: pause)
    }

    private func textTool(_ text: String = "Meeting moved to Friday") throws -> (FakeTool, URL) {
        let file = try CapturePictures.text([.init(text: text, x: 30, y: 30)], size: CGSize(width: 600, height: 110))
        return (FakeTool { .taken(file) }, file)
    }

    @Test func grabbedTextLandsOnTheClipboardAndNoPictureStays() async throws {
        let (tool, file) = try textTool()
        let model = makeModel(tool)
        var said: [String] = [], closed = 0
        model.announce = { event, _ in said.append(event.text) }
        model.closePanel = { closed += 1; #expect(tool.actions.isEmpty) }
        #expect(model.perform(.text))
        await model.settle()
        #expect(pasteboard.string(forType: .string) == "Meeting moved to Friday")
        #expect(model.reading?.text == "Meeting moved to Friday")
        #expect(said == ["Meeting moved to…"])
        #expect(closed == 1)
        #expect(model.phase == .idle)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(store.load().isEmpty)
    }

    @Test func pictureGoesWhereItWasAskedTo() async throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let inbox = NotificationCenter()
        var arrived: [String] = []
        let observer = inbox.addObserver(forName: ShelfInbox.name, object: nil, queue: nil) { note in
            MainActor.assumeIsolated { arrived += [ShelfInbox.read(note)?.name].compactMap { $0 } }
        }
        defer { inbox.removeObserver(observer) }

        try await makeAndTake(inbox)
        #expect(pasteboard.data(forType: .png) != nil)
        pasteboard.clearContents()

        preferences.values.captureOptions.destination = .shelf
        try await makeAndTake(inbox)
        #expect(arrived.count == 1 && arrived[0].hasSuffix(".png"))
        #expect(pasteboard.data(forType: .png) == nil)

        let folder = store.folder.appending(path: "mine")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        preferences.values.captureOptions.destination = .folder
        preferences.values.captureOptions.folder = folder.path
        let model = try await makeAndTake(inbox)
        #expect(CaptureStore(folder: folder).load().count == 1)
        #expect(model.pictures.count == 3)
        preferences.values.captureOptions.kept = 0
        #expect(model.pictures.isEmpty)
    }

    @discardableResult
    private func makeAndTake(_ inbox: NotificationCenter) async throws -> CaptureModel {
        let model = makeModel(try textTool().0, inbox: inbox)
        model.perform(.area)
        await model.settle()
        #expect(model.problem == nil)
        return model
    }

    @Test func aFolderThatIsGoneIsReported() async throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        preferences.values.captureOptions.destination = .folder
        preferences.values.captureOptions.folder = "/nowhere/at/all"
        let model = makeModel(try textTool().0)
        model.perform(.window)
        await model.settle()
        #expect(model.problem == .notSaved)
        // The picture is still on the tile.
        #expect(store.load().count == 1)
    }

    @Test func cancellingSaysNothingAndKeepsTheClipboard() async {
        pasteboard.clearContents()
        pasteboard.setString("before", forType: .string)
        let model = makeModel(FakeTool { .cancelled })
        model.announce = { _, _ in Issue.record("Nothing to say") }
        model.perform(.text)
        await model.settle()
        #expect(model.problem == nil && model.reading == nil && model.phase == .idle)
        #expect(pasteboard.string(forType: .string) == "before")
    }

    @Test func asksForPermissionOnlyWhenUsed() async throws {
        var asked = 0, isGranted = false
        let (tool, _) = try textTool()
        let model = makeModel(tool, access: CaptureAccess(isGranted: { isGranted }, ask: { asked += 1 }))
        model.closePanel = { Issue.record("The panel stays, to explain") }
        model.start()
        model.setVisible(true)
        #expect(asked == 0 && !model.needsPermission)
        #expect(!model.perform(.text))
        #expect(asked == 1 && model.needsPermission && tool.actions.isEmpty)
        isGranted = true
        model.setVisible(true)
        #expect(!model.needsPermission)
        model.closePanel = {}
        #expect(model.perform(.text))
        await model.settle()
        #expect(asked == 1 && tool.actions == [.text])
    }

    @Test func readsAClipboardPictureWithoutPermission() async throws {
        let (_, file) = try textTool()
        defer { try? FileManager.default.removeItem(at: file) }
        let model = makeModel(FakeTool { .failed }, access: CaptureAccess(isGranted: { false }, ask: {}))
        pasteboard.clearContents()
        model.readClipboard()
        #expect(model.problem == .noPicture)
        pasteboard.setData(try Data(contentsOf: file), forType: .png)
        model.readClipboard()
        await model.settle()
        #expect(model.reading?.text == "Meeting moved to Friday")
        #expect(model.problem == nil)
    }

    @Test func countsDownForPicturesOnly() async throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        preferences.values.captureOptions.delay = 3
        var said: [String] = []
        let model = makeModel(try textTool().0)
        model.announce = { event, _ in said.append(event.text) }
        model.perform(.area)
        await model.settle()
        #expect(said == ["3", "2", "1", "Copied"])
        said = []
        let text = makeModel(try textTool().0)
        text.announce = { event, _ in said.append(event.text) }
        text.perform(.text)
        await text.settle()
        #expect(said == ["Meeting moved to…"])
    }

    /// Opened from Search without being on a page, closing the panel for the picture stops the component.
    @Test func stoppingLetsACaptureFinish() async throws {
        let (tool, _) = try textTool()
        let model = makeModel(tool)
        model.closePanel = { [weak model] in model?.stop() }
        model.perform(.text)
        model.stop()
        await model.settle()
        #expect(tool.actions == [.text])
        #expect(pasteboard.string(forType: .string) == "Meeting moved to Friday")
    }

    @Test func reachableFromSearchAndShortcuts() {
        #expect(Set(CaptureAction.allCases.map(QuickCommand.capture)).isSubset(of: QuickCommand.all))
        let ids = HotKeyCenter.Action.allCases.map(\.id)
        #expect(Set(ids).count == ids.count && ids.allSatisfy { HotKeyCenter.Action(id: $0)?.id == $0 })
        let key = HotKey(keyCode: 17, modifiers: [.command, .shift])
        preferences.values.captureOptions.shortcuts[.text] = key
        #expect(preferences.values.namedShortcuts(except: .quick).contains { $0.name == "Grab text" && $0.key == key })
        #expect(!preferences.values.namedShortcuts(except: .capture(.text)).contains { $0.key == key })
    }

    @Test func shortcutsAnswerOnlyWhileInUse() {
        let key = HotKey(keyCode: 17, modifiers: [.command, .shift])
        preferences.values[shortcut: .capture(.text)] = key
        #expect(preferences.values.activeShortcut(.capture(.text)) == nil)
        preferences.values.pinned = [.capture]
        #expect(preferences.values.activeShortcut(.capture(.text)) == key)
    }

    @Test func aSharedSetupLeavesTheFolderAndShortcutsOut() throws {
        preferences.values.captureOptions = CaptureOptions(actions: [.text, .area], destination: .folder, folder: "/Users/maya/Private", kept: 5, delay: 3, shortcuts: [.text: HotKey(keyCode: 17, modifiers: [.command])])
        preferences.values.addSetup(named: "Work")
        let fields = SetupFile(try #require(preferences.values.setups.first)).fields
        #expect(fields["captureOptions.actions"] as? [String] == ["text", "area"] && fields["captureOptions.delay"] as? Int == 3)
        #expect(["folder", "kept", "shortcuts"].allSatisfy { fields["captureOptions.\($0)"] == nil })
    }

    @Test func escapeLeavesAMessageAndACountdown() async throws {
        let model = makeModel(FakeTool { .failed })
        #expect(!model.escape())
        model.perform(.area)
        await model.settle()
        #expect(model.problem == .notTaken && model.escape() && model.problem == nil && !model.escape())

        preferences.values.captureOptions.delay = 3
        let waiting = makeModel(FakeTool { .failed }, pause: { _ in try await Task.sleep(for: .seconds(60)) })
        waiting.perform(.area)
        try await eventually("Counting") { waiting.phase == .waiting(3) }
        #expect(waiting.escape() && waiting.phase == .idle)

        let blocked = makeModel(FakeTool { .failed }, access: CaptureAccess(isGranted: { false }, ask: {}))
        blocked.perform(.text)
        #expect(blocked.needsPermission && blocked.escape() && !blocked.needsPermission)
    }

    @Test func askingAgainCallsTheCountdownOff() async throws {
        preferences.values.captureOptions.delay = 3
        let tool = FakeTool { .failed }
        let model = makeModel(tool, pause: { _ in try await Task.sleep(for: .seconds(60)) })
        model.perform(.area)
        try await eventually("Counting") { model.phase == .waiting(3) }
        model.perform(.area)
        #expect(model.phase == .idle)
        #expect(tool.actions.isEmpty)
    }

    @Test func textFromAnEarlierPictureKeepsIt() async throws {
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let model = makeModel(try textTool().0)
        model.perform(.area)
        await model.settle()
        let picture = try #require(model.pictures.first)
        model.readText(in: picture)
        await model.settle()
        #expect(model.reading?.text == "Meeting moved to Friday")
        #expect(model.pictures == [picture])
        model.remove(picture)
        #expect(model.pictures.isEmpty)
    }

    @Test func demoTouchesNothing() {
        let model = makeModel(FakeTool { .failed }, access: CaptureAccess(isGranted: { false }, ask: { Issue.record("Asked") }))
        model.loadDemo()
        #expect(model.perform(.text))
        model.readClipboard()
        model.removeAll()
        #expect(!model.pictures.isEmpty && model.phase == .idle)
    }
}
