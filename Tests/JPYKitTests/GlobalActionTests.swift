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
    private let dark = Switch(), icons = Switch()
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
            preferences: preferences, calendar: CalendarModel(preferences: preferences, reader: events) { link, _ in log.joined.append(link.url.lastPathComponent) },
            timer: TimerModel(preferences: preferences, defaults: nil),
            tools: ToolsModel(microphone: Microphone(inputs: mic, defaults: nil), darkMode: dark, desktopIcons: icons, preferences: preferences),
            prompter: PrompterModel(preferences: preferences, directory: folder, defaults: nil, beat: .milliseconds(5)),
            system: SystemModel(preferences: preferences, speed: SpeedTest(defaults: nil) { SpeedTestTests.answer }))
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

    @Test func theSwitchesSayWhatTheMacIsNow() async {
        await run(.darkMode)
        #expect(dark.isOn == true && notice == "Dark mode on")
        await run(.darkMode)
        #expect(dark.isOn == false && notice == "Dark mode off")
        await run(.desktopIcons)
        #expect(icons.isOn == true && notice == "Desktop icons hidden" && log.revealed.isEmpty)
        icons.isOn = nil
        await run(.desktopIcons)
        #expect(notice == "Desktop icons not available")
    }

    @Test func theSpeedTestShowsItselfOrSaysTheResultBesideTheCamera() async throws {
        services.system.speed.ended = { [unowned services] in services.speedTestEnded($0) }
        await run(.speedTest)
        #expect(log.revealed == [.system] && services.system.speed.isShown)
        // Nobody has it on screen here.
        try await eventually("said") { services.hud.current?.leading == "Down 243 Mb/s" }
        #expect(notice == "Up 38 Mb/s" && services.system.speed.last?.pace == .fair)
        services.speedTestEnded(nil)
        #expect(notice == "No connection" && services.hud.current?.leading == nil)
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

    @Test func aTypedEventIsAddedOrSaysWhyNot() async throws {
        #expect(QuickAction.parse("event") == nil && QuickAction.parse("meeting notes") == nil)
        let action = try #require(QuickAction.parse("event Lunch with Sam 1pm"))
        #expect(action.title == "Add “Lunch with Sam” to Calendar" && action.activity == .calendar && action.summary.contains("1"))
        #expect(!services.perform(action), "The tile shows it")
        #expect(events.added.isEmpty, "Showing the tile picks today, so it waits for that")
        services.onAppear.removeValue(forKey: .calendar)?()
        try await eventually("added") { events.added == ["Lunch with Sam"] }
        #expect(services.calendar.draft == nil)
        events.refuses = true
        services.calendar.add("Dinner 7pm")
        try await eventually("refused") { services.calendar.draft?.failure != nil }
        #expect(services.calendar.draft?.text == "Dinner 7pm")
        services.calendar.draft = nil
        events.answer = .notAsked
        services.calendar.add("Dinner 8pm")
        try await eventually("kept") { services.calendar.draft?.text == "Dinner 8pm" }
        #expect(events.asked == 0 && events.added.count == 1)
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

    // MARK: A timer on no page, after a restart

    /// The same Mac after jpy was started again, with what the timer had saved.
    private func restarted(_ phase: Countdown.Phase?, _ session: FocusSession? = nil, at time: TestClock) throws -> (services: Services, heard: Heard) {
        let defaults = MemoryDefaults(), preferences = Preferences(defaults: nil), heard = Heard()
        preferences.values.pages = [Page(left: .weather, right: nil)]
        (preferences.values.pinned, preferences.values.compactOrder, preferences.values.timerOptions.startsBreaks) = ([], [], false)
        if let phase { defaults.set(try JSONEncoder().encode(Countdown(duration: 600, phase: phase, session: session)), forKey: TimerModel.storageKey) }
        let services = Services(preferences: preferences, timer: TimerModel(preferences: preferences, defaults: defaults, clock: { time.now }, ring: { _ in heard.rings += 1 }))
        services.timer.warn = { heard.said.append($0) }
        services.resumeTimer()
        return (services, heard)
    }

    private final class Heard {
        var rings = 0
        var said: [HUDEvent] = []
    }

    @Test(arguments: [nil, .focus(minutes: 25)] as [FocusSession?]) func aTimerOnNoPageGoesOnAfterARestart(session: FocusSession?) async throws {
        let time = TestClock(), (services, heard) = try restarted(.running(end: time.now + 300), session, at: time)
        #expect(services.isVisiting(.timer) && services.timer.countdown.isRunning && services.timer.countdown.session == session)
        #expect(!services.timer.isTicking, "Nothing shows it, so nothing redraws")
        time.now += 301
        services.timer.clockChanged()
        #expect(heard.rings == 1 && services.timer.announcesEnd)
        try await eventually("the end is said") { services.hud.current?.text == (session == nil ? "Time is up" : "Focus over") }
        services.timer.setVisible(true)
        services.timer.setVisible(false)
        try await eventually("the timer is released") { !services.isVisiting(.timer) }
    }

    @Test func aTimerThatEndedBeforeTheRestartIsSaidOnceAndReleased() throws {
        let time = TestClock(), end = time.now - 600, (services, heard) = try restarted(.running(end: end), at: time)
        #expect(heard.said.map(\.leading) == ["Timer"] && heard.said.map(\.text) == ["Ended \(services.timer.label(end))"])
        #expect(heard.rings == 0 && !services.isVisiting(.timer))
        services.resumeTimer()
        #expect(heard.said.count == 1)
    }

    @Test(arguments: [nil, .idle, .paused(remaining: 60), .finished(at: Date(timeIntervalSinceReferenceDate: 0))] as [Countdown.Phase?])
    func withoutARunningTimerNothingStarts(phase: Countdown.Phase?) throws {
        let (services, heard) = try restarted(phase, at: TestClock())
        #expect(!services.isVisiting(.timer) && services.timer.countdown == Countdown() && heard.said.isEmpty && heard.rings == 0)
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
            #expect(values[shortcut: action] == key)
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
            model.typed = query
            model.run(try #require(model.selected), paster: paster)
            #expect(done.last == expected)
        }
        model.typed = "design"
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

    @Test(arguments: [("mute", GlobalAction.microphone), ("focus", .focus), ("join", .join), ("play", .script), ("pause", .script), ("stop focus", .focus), ("clean keyboard", .lockKeyboard), ("dark mode", .darkMode), ("light mode", .darkMode), ("hide desktop", .desktopIcons), ("daily note", .today), ("today's note", .today)])
    func theyAreCommandsToo(query: String, action: GlobalAction) {
        let model = search()
        model.query = query
        #expect(model.selected?.content == .command(.act(action)))
    }

    // MARK: Speed
}

private final class Switch: SwitchAccess {
    var isOn: Bool? = false
    nonisolated init() {}
    func set(_ isOn: Bool) { self.isOn = isOn }
    func listen(_ onChange: @escaping @MainActor () -> Void) {}
    func stopListening() {}
}

private final class Mic: AudioInputs, InputDevice {
    var isMuted = false
    var isThere = true
    var listens = 0
    nonisolated init() {}
    var current: (any InputDevice)? { isThere ? self : nil }
    var all: [any InputDevice] { isThere ? [self] : [] }
    func select(_ id: String) -> Bool { false }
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
    var added: [String] = []
    var refuses = false
    func add(_ event: NewEvent, to calendarID: String?) async throws {
        if refuses { throw CocoaError(.fileWriteUnknown) }
        added.append(event.title)
    }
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
