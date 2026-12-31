import AppKit
import AVFoundation
import Testing
@testable import JPYKit

/// Every component is added, shown, hidden and removed many times, then let go. A timer, task or observer
/// that keeps running holds on to its model, so a model that is freed has gone quiet.
@MainActor @Suite struct LifecycleTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-lifecycle-\(UUID())")

    @Test(arguments: ActivityID.allCases)
    func goesQuietAfterManyRounds(_ activity: ActivityID) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let preferences = Preferences(defaults: nil)
        weak var released: (any ActivityModel)?
        do {
            let model = make(activity, preferences)
            released = model
            for round in 0..<25 {
                preferences.values.setShowsWhileClosed(activity, round.isMultiple(of: 2))
                model.start()
                // Showing the weather asks the network.
                if activity != .weather { model.setVisible(true) }
                if round.isMultiple(of: 5) { try await Task.sleep(for: .milliseconds(2)) }
                model.setVisible(false)
                model.stop()
            }
            preferences.values.setShowsWhileClosed(activity, true)
            #expect(!isBusy(model))
        }
        try await eventually("\(activity) is still held by something") { released == nil }
    }

    private func isBusy(_ model: any ActivityModel) -> Bool {
        switch model {
        case let model as ClipboardModel: model.isPolling
        case let model as ClocksModel: model.isTicking
        case let model as TimerModel: model.isTicking
        case let model as MirrorModel: model.phase != .off
        case let model as AgentsModel: model.samplingMode != nil
        case let model as SystemModel: model.plan != nil
        default: false
        }
    }

    /// The real models with nothing real behind them: no user files, permissions, camera or network.
    private func make(_ activity: ActivityID, _ preferences: Preferences) -> any ActivityModel {
        switch activity {
        case .calendar: return CalendarModel(preferences: preferences, reader: QuietEvents())
        case .weather: return WeatherModel(preferences: preferences)
        case .timer:
            let model = TimerModel(preferences: preferences, defaults: nil)
            model.setDuration(600)
            model.startTimer()
            return model
        case .shelf: return ShelfModel(store: ShelfStore(folder: folder), preferences: preferences, inbox: NotificationCenter())
        case .agents:
            return AgentsModel(preferences: preferences, reader: AgentsReader(paths: AgentPaths(
                codex: folder.appending(path: "a"), claude: folder.appending(path: "b"), claudeLimits: folder.appending(path: "c"))))
        case .system: return SystemModel(preferences: preferences)
        case .mirror:
            return MirrorModel(camera: QuietCamera(), access: CameraAccess(status: { .authorized }, request: { true }),
                               preferences: preferences, pasteboard: .withUniqueName(), inbox: NotificationCenter())
        case .tasks:
            return TasksModel(connections: Connections(store: MemorySecretStore(), defaults: nil), reminders: QuietReminders(), preferences: preferences)
        case .pulls: return PullsModel(connections: Connections(store: MemorySecretStore(), defaults: nil), preferences: preferences)
        case .clipboard: return ClipboardModel(preferences: preferences, folder: folder, pasteboard: .withUniqueName(), playSound: {})
        case .notes: return NotesModel(directory: folder, notificationCenter: NotificationCenter(), preferences: preferences)
        case .clocks: return ClocksModel(preferences: preferences)
        case .tools:
            return ToolsModel(awake: KeepAwake(defaults: nil), colors: ColorPicker(defaults: nil, sample: { _ in }, write: { _ in }),
                              microphone: Microphone(defaults: nil), plainText: PlainText(pasteboard: .withUniqueName()), preferences: preferences)
        case .windows: return WindowsModel(control: QuietWindows(), frontApp: { nil }, preferences: preferences)
        case .prompter: return PrompterModel(preferences: preferences, directory: folder, defaults: nil)
        case .script: return ScriptModel(preferences: preferences)
        case .countdown: return CountdownModel(preferences: preferences)
        case .devices: return DevicesModel(preferences: preferences)
        case .capture: return CaptureModel(preferences: preferences, access: CaptureAccess(isGranted: { false }, ask: {}), store: CaptureStore(folder: folder))
        }
    }

    // MARK: Preferences

    /// Changes something unrelated and waits until everyone who watches preferences has had a turn.
    private func changeSomethingElse(_ preferences: Preferences) async throws {
        var seen = 0
        let last = ChoiceWatch { preferences.values.calmMotion } onChange: { _ in seen += 1 }
        preferences.values.calmMotion.toggle()
        try await eventually("the change arrived") { seen == 2 }
        for _ in 0..<20 { await Task.yield() }
        withExtendedLifetime(last) {}
    }

    @Test func clocksFollowOneChoiceOnceHoweverOftenTheyWereAdded() async throws {
        let preferences = Preferences(defaults: nil)
        var reads = 0
        let model = ClocksModel(preferences: preferences, now: { reads += 1; return Date(timeIntervalSince1970: 1_800_000_000) })
        for _ in 0..<20 { model.start(); model.stop() }
        model.start()
        preferences.values.setShowsWhileClosed(.clocks, true)
        try await eventually("ticks") { model.isTicking }
        for _ in 0..<20 { await Task.yield() }
        reads = 0
        try await changeSomethingElse(preferences)
        // On a slow machine the minute itself can pass meanwhile. Twenty leftovers would read twenty times.
        #expect(reads <= 1)
        model.stop()
    }

    /// Ranking again also put a scrolled list back to its first page.
    @Test func unrelatedChoicesDoNotRankTheClipboardAgain() async throws {
        let preferences = Preferences(defaults: nil)
        let model = ClipboardModel(preferences: preferences, folder: folder, pasteboard: .withUniqueName(), playSound: {})
        model.loadDemo()
        for number in 0..<310 {
            model.keep(try #require(ClipboardReader.entry(for: .string("Copy \(number)", rich: []), source: .unknown, date: .now)))
        }
        model.finder.showMore()
        let shown = model.finder.rows.count
        #expect(shown > 300)
        try await changeSomethingElse(preferences)
        #expect(model.finder.rows.count == shown)
    }

    /// Clocks touch no file and ask for nothing, and nothing else runs here.
    @Test func aComponentRemovedOnScreenRunsUntilItLeaves() {
        let preferences = Preferences(defaults: nil)
        (preferences.values.pages, preferences.values.pinned) = ([], [.clocks])
        (preferences.values.compactOrder, preferences.values.clipboardShortcut) = ([], nil)
        let services = Services(preferences: preferences)
        services.syncRunning()
        services.viewAppeared(.clocks)
        #expect(services.clocks.isTicking)
        preferences.values.pinned = []
        services.syncRunning()
        #expect(services.clocks.isTicking)
        services.viewDisappeared(.clocks)
        #expect(!services.clocks.isTicking)
    }

    @Test func aStoppedTimerDoesNotTick() {
        let preferences = Preferences(defaults: nil)
        preferences.values.setShowsWhileClosed(.timer, true)
        let model = TimerModel(preferences: preferences, defaults: nil)
        model.start()
        model.startTimer()
        #expect(model.isTicking)
        model.stop()
        #expect(!model.isTicking)
    }

    /// Wakes in the same step, so clipboard watchers in other tests never notice.
    @Test func theClipboardPausesWhileTheDisplayIsOff() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let clipboard = ClipboardModel(preferences: Preferences(defaults: nil), folder: folder, pasteboard: .withUniqueName(), playSound: {})
        clipboard.start()
        await clipboard.loaded()
        #expect(clipboard.isPolling)
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        let duringSleep = clipboard.isPolling
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(!duringSleep && clipboard.isPolling)
        clipboard.stop()
        #expect(!clipboard.isPolling)
    }

    @Test func largePreviewsStayInsideTheMemoryLimit() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "a.png")
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 900, bitsPerSample: 8, samplesPerPixel: 4,
                                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        let pictures = ClipboardPictures()
        let items = (0..<40).map { ClipboardItem(id: "\($0)", kind: .image, text: "", files: [], found: nil, source: .unknown, date: .now) }
        for item in items { _ = await pictures.load(item, .preview, from: url) }
        let kept = items.filter { pictures.cached($0, .preview) != nil }.count
        #expect(kept > 0 && kept * 900 * 900 * 4 <= ClipboardPictures.memoryLimit)

        _ = await pictures.load(items[0], .row, from: url)
        pictures.forgetPreviews()
        #expect(items.allSatisfy { pictures.cached($0, .preview) == nil } && pictures.cached(items[0], .row) != nil)
    }
}

private struct QuietEvents: EventReading {
    func access() async -> CalendarAccess { .granted }
    func requestAccess() async {}
    func calendars() async -> CalendarList { CalendarList() }
    func events(in interval: DateInterval) async -> [CalendarEvent] { [] }
    func add(_ event: NewEvent, to calendarID: String?) async throws {}
    func syncAccounts() async {}
}

private struct QuietReminders: RemindersProvider {
    let id = ConnectorID.reminders
    let access = RemindersAccess.granted
    func requestAccess() async {}
    func today(_ query: TaskQuery) async -> TaskList { TaskList(items: [], places: [], done: []) }
    func complete(_ item: TaskItem) async {}
    func undoComplete(_ item: TaskItem) async {}
    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) async {}
    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) async {}
}

private struct QuietWindows: WindowControl {
    func hasAccess(to app: WindowsModel.Target?) -> Bool { false }
    func requestAccess(to app: WindowsModel.Target?) {}
    func front(of pid: pid_t, area: SnapArea) async -> FrontWindow { FrontWindow(layout: nil, canRestore: false) }
    func perform(_ action: WindowAction, pid: pid_t, area: SnapArea, cycles: Bool) async -> FrontWindow { FrontWindow(layout: nil, canRestore: false) }
    func toggleFill(at point: CGPoint, area: SnapArea) async -> Bool { false }
}

@MainActor private final class QuietCamera: MirrorCamera {
    let session = AVCaptureSession()
    var onEvent: ((CameraEvent) -> Void)?
    func start(preferred: String?, completion: @escaping @MainActor (Result<CameraFeed, CameraProblem>) -> Void) {}
    func stop() {}
    func takePhoto(completion: @escaping @MainActor (Data?) -> Void) { completion(nil) }
    func findCameras(completion: @escaping @MainActor ([CameraOption]) -> Void) { completion([]) }
}
