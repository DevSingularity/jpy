import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// Every component here is on no page, and nothing real is touched: no microphone, calendar, script or saved timer.
@MainActor @Suite(.serialized) struct GlobalActionTests {
    private final class Log {
        var joined: [String] = []
        var revealed: [ActivityID] = []
    }

    private let log = Log()
    private let mic = Mic()
    private let events: Events
    private let services: Services

    init() {
        TestWindows.refusesOtherProcesses
        let preferences = Preferences(defaults: nil), log = log, events = Events()
        preferences.values.pages = [Page(left: .weather, right: nil)]
        (preferences.values.pinned, preferences.values.compactOrder, preferences.values.timerSound) = ([], [], false)
        self.events = events
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-actions-\(UUID().uuidString)")
        services = Services(
            preferences: preferences, calendar: CalendarModel(preferences: preferences, reader: events) { log.joined.append($0.url.lastPathComponent) },
            timer: TimerModel(preferences: preferences, defaults: nil),
            tools: ToolsModel(microphone: Microphone(inputs: mic, defaults: nil), preferences: preferences),
            prompter: PrompterModel(preferences: preferences, directory: folder, defaults: nil, beat: .milliseconds(5)))
    }

    private func run(_ action: GlobalAction) async { await services.run(action) { log.revealed.append($0) } }
    private var notice: String? { services.hud.current?.text }

    private func event(_ title: String, in minutes: Double, call: String? = nil, lasting: Double = 30) -> CalendarEvent {
        let start = Date() + minutes * 60
        return CalendarEvent(item: title, title: title, start: start, end: start + lasting * 60, calendarID: "a", color: .red,
                             meeting: call.flatMap { MeetingLink(URL(string: "https://zoom.us/j/\($0)")!) })
    }

    // MARK: Microphone

    @Test func theMicrophoneSaysWhichItIsAndIsNotListenedTo() async {
        await run(.microphone)
        #expect(mic.isMuted && notice == "Mic muted" && services.visibleHUD != nil)
        await run(.microphone)
        #expect(!mic.isMuted && notice == "Mic on")
        #expect(mic.listens == 0 && log.revealed.isEmpty)
        mic.isThere = false
        await run(.microphone)
        #expect(notice == "No microphone")
    }

    // MARK: Join

    @Test func joinsTheNearestCall() async {
        events.found = [event("Lunch", in: 1), event("Now", in: -20, call: "now"), event("Next", in: 4, call: "next"), event("Later", in: 50, call: "later")]
        await run(.join)
        #expect(log.joined == ["next"] && notice == nil && events.reads == 1)
        // Again, for a call that dropped.
        await run(.join)
        #expect(log.joined == ["next", "next"])
    }

    @Test func neverJoinsACallThatIsFarAwayOrOver() async {
        events.found = [event("Tomorrow", in: 600, call: "a"), event("Over", in: -60, call: "b")]
        await run(.join)
        #expect(log.joined.isEmpty && notice == "No call soon")
    }

    @Test func withoutAccessTheCalendarIsShownAndNothingIsAsked() async {
        events.answer = .notAsked
        await run(.join)
        #expect(log.revealed == [.calendar] && events.asked == 0 && events.reads == 0 && log.joined.isEmpty)
    }

    // MARK: Focus

    @Test func focusRunsOnNoPageAndLeavesNothingBehind() async {
        await run(.focus)
        #expect(services.timer.countdown.isRunning && services.timer.countdown.session?.isFocus == true && notice == "Focus, 25 min")
        #expect(!services.timer.isTicking, "Nothing shows it, so nothing redraws")
        await run(.focus)
        #expect(services.timer.countdown.phase == .idle && notice == "Focus stopped")
        #expect(!services.isVisiting(.timer))
    }

    @Test func theEndIsSaidWhenTheTimerIsNotInTheNotch() async throws {
        await run(.focus)
        services.timer.showDemoEnd(of: .focus(minutes: 25))
        try await eventually("the end is said") { notice == "Focus over" }
        #expect(services.isVisiting(.timer), "Until the sound and the message are over")
        services.timer.setVisible(true)
        services.timer.setVisible(false)
        try await eventually("the timer is released") { !services.isVisiting(.timer) }
    }

    // MARK: Script

    @Test func theScriptOpensThenPlaysThenPauses() async throws {
        services.prompter.archive.loadIfNeeded()
        services.prompter.text = String(repeating: "word ", count: 80)
        await run(.script)
        #expect(log.revealed == [.prompter] && services.prompter.phase == .paused, "Not before it is on screen")
        services.viewAppeared(.prompter)
        #expect(services.prompter.phase != .paused && services.state.holds == 1)
        await run(.script)
        try await eventually("the count is skipped") { services.prompter.phase == .playing }
        await run(.script)
        #expect(services.prompter.phase == .paused && services.state.holds == 0)
        services.viewDisappeared(.prompter)
        #expect(!services.isVisiting(.prompter))
    }

    // MARK: Shortcuts

    @Test func shortcutsStartEmptyAndSurvive() {
        var values = PreferenceValues()
        #expect(GlobalAction.allCases.allSatisfy { values[shortcut: .act($0)] == nil })
        let key = HotKey(keyCode: 46, modifiers: [.control, .option])
        for action in HotKeyCenter.Action.allCases {
            values[shortcut: action] = key
            #expect(values[shortcut: action] == key && HotKeyCenter.Action(id: action.id) == action)
        }
        #expect(Preferences.decode(Preferences.encode(values)) == values)
        values.addSetup(named: "Work")
        #expect(PreferenceValues.personal.contains("actionShortcuts"))
        // Two of jpy's own, wherever they are stored.
        #expect(values.namedShortcuts(except: .act(.join)).map(\.name).contains("Clocks window"))
        #expect(values.activeShortcut(.act(.focus)) == key && values.activeShortcut(.window(.fill)) == nil)
    }

    // MARK: Links

    @Test func aSecondCopyPassesItsLinksOn() async throws {
        let name = Notification.Name("jpy-test-\(UUID().uuidString)")
        var received: [URL] = []
        let relay = LinkRelay(name: name) { received.append($0) }
        LinkRelay.pass(on: [URL(string: "jpy://open/clocks")!, URL(string: "jpy://open/script")!, URL(string: "https://example.com")!], name: name)
        try await eventually("the link arrives") { !received.isEmpty }
        #expect(received.map(\.absoluteString) == ["jpy://open/clocks"])
        withExtendedLifetime(relay) {}
    }

    // MARK: Search

    private func search(events: [CalendarEvent] = [], tasks: [TaskItem] = [], shown: @escaping (String) -> Void = { _ in }) -> QuickModel {
        let model = QuickModel(preferences: services.preferences, folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), finder: Nothing())
        model.perform = { _ in }
        model.act = { shown($0.title) }
        model.agendaSource = QuickAgendaSource(load: { QuickAgenda(events: events, tasks: tasks) }, join: { shown("join \($0.title)") },
                                               show: { shown("show \($0.title)") }, open: { shown("open \($0.title)") })
        return model
    }

    private var paster: Paster { Paster(preferences: services.preferences) {} }

    @Test func findsEventsAndTasks() async throws {
        var done: [String] = []
        let task = TaskItem(source: .todoist, key: "1", title: "Review the contract")
        let model = search(events: [event("Design review", in: 5, call: "a"), event("Quarterly review", in: 300, call: "b"), event("Dentist", in: 100)], tasks: [task]) { done.append($0) }
        model.opened()
        try await eventually("they are loaded") {
            model.query = ""
            model.query = "review"
            return model.items.contains { $0.title == "Join Design review" }
        }
        let titles = model.items.map(\.title)
        #expect(titles.contains("Quarterly review") && titles.contains("Review the contract"))
        for (query, expected) in [("join design", "join Design review"), ("dentist", "show Dentist"), ("contract", "open Review the contract")] {
            model.query = query
            model.run(try #require(model.selected), paster: paster)
            #expect(done.last == expected)
        }
        model.query = "design"
        model.run(try #require(model.selected), secondary: true, paster: paster)
        #expect(done.last == "show Design review")
        #expect(!model.hasUsage, "What is in the calendar is not written down")
        model.closed()
        model.query = "dentist"
        #expect(!model.items.contains { $0.title == "Dentist" })
    }

    @Test func readingForSearchNeverAsks() async {
        events.answer = .notAsked
        #expect(await services.calendar.soonEvents() == nil)
        let reminders = Reminders()
        let tasks = TasksModel(connections: Connections(store: MemorySecretStore(), defaults: nil), reminders: reminders)
        #expect(await tasks.knownItems().isEmpty && reminders.reads == 0 && reminders.asked == 0)
        reminders.access = .granted
        #expect(await tasks.knownItems().map(\.title) == ["Water the plants"] && reminders.asked == 0)
    }

    @Test func offersToUseWhatWasTyped() throws {
        services.preferences.values.pages = [Page(left: .tasks, right: .notes)]
        var done: [String] = []
        let model = search { done.append($0) }
        model.links = QuickLink.standard
        model.query = "call the qzx printer"
        #expect(model.sections.map(\.title) == ["Use what you typed"])
        #expect(model.items.count == 3 && Set(model.items.map(\.id)).count == 3 && model.selected?.isLink == true)
        model.items.dropFirst().forEach { model.run($0, paster: paster) }
        #expect(done == ["Add “call the qzx printer” as a task", "Add “call the qzx printer” as a note"] && !model.hasUsage)
        // Only as the last resort, and not where it cannot work.
        model.query = "clocks"
        #expect(model.items.last?.isLink == true && !model.items.contains { $0.id == "action:tasks" })
        services.preferences.values.pages = [Page(left: .weather, right: nil)]
        model.query = "call the qzx printer again"
        #expect(model.items.count == 1)
        model.query = "5/0"
        #expect(model.items.isEmpty)
    }

    @Test func switchesSetups() throws {
        services.preferences.values.addSetup(named: "Work")
        services.preferences.values.addSetup(named: "Travel")
        let work = try #require(services.preferences.values.setups.first)
        let model = search()
        var commands: [QuickCommand] = []
        model.perform = { commands.append($0) }
        model.query = "use work"
        #expect(model.selected?.title == "Use Work")
        model.run(try #require(model.selected), paster: paster)
        #expect(commands == [.setup(work.id, name: "Work")])
        model.query = "use travel"
        #expect(!model.items.contains { $0.title == "Use Travel" }, "Already in use")
    }

    @Test(arguments: [("mute", GlobalAction.microphone), ("focus", .focus), ("join", .join), ("play", .script), ("pause", .script), ("stop focus", .focus)])
    func theFourAreCommandsToo(query: String, action: GlobalAction) {
        let model = search()
        model.query = query
        #expect(model.selected?.content == .command(.act(action)))
    }

    // MARK: Speed

    private nonisolated static let rounds = ProcessInfo.processInfo.environment["JPY_TIMING"].flatMap(Int.init) ?? 0

    /// JPY_TIMING=5 scripts/test.sh -c release -Xswiftc -enable-testing --filter everyKeystroke
    /// A Mac that has been busy for long slows its cores to a third, and then this fails without a change in the code.
    @Test(.enabled(if: rounds > 0)) func everyKeystrokeFitsAFrame() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        (1...12).forEach { services.preferences.values.addSetup(named: "Setup \($0)") }
        services.quick.setApps((0..<600).map { AppEntry(name: "Some Vendor Application \($0) Pro", path: "/Applications/\($0).app", version: nil) })
        let source = ClipboardSource(bundleID: "com.apple.mail", name: "Mail")
        services.clipboard.finder.update((0..<10_000).map {
            ClipboardItem(id: "\($0)", kind: .text, text: "Copy number \($0), with a sentence that is about as long as most things people copy in a day. Ref \($0 * 7)",
                          source: source, date: Date() - Double($0) * 60)
        })
        services.state.phase = .open
        services.state.tall = .quick
        let host = NSHostingView(rootView: NotchRootView(services: services))
        let window = offscreen(host, CGSize(width: 760, height: 440))
        func time(_ work: () -> Void) -> Double {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            work()
            return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6
        }
        /// Processor time, so other work on the machine counts less. The middle of all rounds.
        func measure(_ name: String, _ texts: [String], _ type: (String) -> Void) -> Double {
            let keys = texts.flatMap { text in text.indices.map { String(text[...$0]) } }
            let rounds = (0..<Self.rounds).map { _ in keys.map { key in (match: time { type(key) }, layout: time { host.layoutSubtreeIfNeeded() }) } }
            func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
            let results = keys.indices.map { index in
                (key: keys[index], match: middle(rounds.map { $0[index].match }), layout: middle(rounds.map { $0[index].layout }))
            }.sorted { $0.match + $0.layout > $1.match + $1.layout }
            for result in results.prefix(6) { print("\(name) “\(result.key)” matching \(result.match) ms, layout \(result.layout) ms") }
            return results[0].match + results[0].layout
        }
        let quick = measure("Search", ["vendor pro", "smvnd", "join design", "use setup", "5 km in mi", "12*3", ":heart", "qzxw print"]) { services.quick.query = $0 }
        services.state.tall = .clipboard
        host.layoutSubtreeIfNeeded()
        let copies = measure("Clipboard", ["ref 69993", "copy number", "zzzz"]) { services.clipboard.finder.query = $0 }
        #if !DEBUG
        #expect(quick < 16 && copies < 16)
        #endif
        withExtendedLifetime(window) {}
    }
}

private final class Mic: AudioInputs, InputDevice {
    var isMuted = false
    var isThere = true
    var listens = 0
    nonisolated init() {}
    var current: (any InputDevice)? { isThere ? self : nil }
    func listen(_ onChange: @escaping @MainActor () -> Void) { listens += 1 }
    func stopListening() {}
    nonisolated var id: String { "mic" }
    nonisolated var name: String { "Mic" }
    nonisolated var mute: Bool? { MainActor.assumeIsolated { isMuted } }
    nonisolated var volume: Float? { nil }
    nonisolated func setMute(_ muted: Bool) { MainActor.assumeIsolated { isMuted = muted } }
    nonisolated func setVolume(_ volume: Float) {}
}

private final class Events: EventReading, @unchecked Sendable {
    var answer = CalendarAccess.granted
    func access() async -> CalendarAccess { answer }
    var found: [CalendarEvent] = []
    var reads = 0
    var asked = 0
    func requestAccess() async { asked += 1 }
    func calendars() async -> CalendarList { CalendarList() }
    func events(in interval: DateInterval) async -> [CalendarEvent] { reads += 1; return found }
    func add(_ event: NewEvent, to calendarID: String?) async throws {}
    func syncAccounts() async {}
}

private final class Reminders: RemindersProvider, @unchecked Sendable {
    let id = ConnectorID.reminders
    var access = RemindersAccess.notAsked
    var reads = 0
    var asked = 0
    func requestAccess() async { asked += 1 }
    func today(_ query: TaskQuery) async -> TaskList {
        reads += 1
        return TaskList(items: [TaskItem(source: .reminders, key: "1", title: "Water the plants")], places: [])
    }
    func complete(_ item: TaskItem) async {}
    func undoComplete(_ item: TaskItem) async {}
    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) async {}
    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) async {}
}

private struct Nothing: FileFinder {
    func files(named words: [String], opened: Bool) async -> [FileEntry] { [] }
}
