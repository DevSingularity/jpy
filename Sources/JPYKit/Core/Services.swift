import SwiftUI

/// Everything the app owns, wired in one place.
@MainActor
final class Services {
    let preferences: Preferences
    let isDemo: Bool
    let state = NotchState()
    let hud = HUDCenter()
    let calendar: CalendarModel
    let weather: WeatherModel
    let timer: TimerModel
    let shelf: ShelfModel
    let agents: AgentsModel
    let system: SystemModel
    let mirror: MirrorModel
    let tasks: TasksModel
    let pulls: PullsModel
    let clipboard: ClipboardModel
    let notes: NotesModel
    let clocks: ClocksModel
    let tools: ToolsModel
    let windows: WindowsModel
    let quick: QuickModel
    let prompter: PrompterModel
    let script: ScriptModel
    let countdown: CountdownModel
    let capture: CaptureModel
    let devices: DevicesModel
    let connections: Connections
    let hardware: HardwareMonitor
    /// Components in windows of their own.
    lazy var standalone = StandaloneWindows(services: self, defaults: isDemo ? nil : .standard)
    let updates: UpdateModel
    private var running: Set<ActivityID> = []
    /// Shown without being on a page, from search or in a window. They run only for the visit.
    private var visiting: Set<ActivityID> = []
    private var viewCounts: [ActivityID: Int] = [:]
    /// Run once when the component is next on screen.
    var onAppear: [ActivityID: () -> Void] = [:]
    private var timerWatch: ChoiceWatch<[Bool]>?
    private var timerEndWatch: ChoiceWatch<TimerPlace?>?
    /// Shows a component and leaves the keyboard where it is. Set by whoever owns the windows.
    var reveal: (ActivityID) -> Void = { _ in }
    private(set) lazy var alerts = HeldAlerts(canBeSeen: { [devices] in devices.canBeSeen() }) { [hud] in hud.show($0, for: $1) }
    private var alertWatch: ChoiceWatch<[Bool]>?
    private(set) lazy var meetingAlerts = MeetingAlertWindows(calendar: calendar, preferences: preferences)
    private var callWatch: ChoiceWatch<Bool>?
    private var setupSwitcher: SetupSwitcher?
    /// Opens the feedback panel, about a failure or empty. Set by the app.
    var openFeedback: ((_ failure: String?) -> Void)?

    init(preferences: Preferences, isDemo: Bool = false, mirror: MirrorModel? = nil, calendar: CalendarModel? = nil, timer: TimerModel? = nil, shelf: ShelfModel? = nil,
         tools: ToolsModel? = nil, prompter: PrompterModel? = nil, clipboard: ClipboardModel? = nil, system: SystemModel? = nil) {
        self.preferences = preferences
        self.isDemo = isDemo
        self.calendar = calendar ?? CalendarModel(preferences: preferences)
        weather = WeatherModel(preferences: preferences)
        self.timer = timer ?? TimerModel(preferences: preferences, defaults: isDemo ? nil : .standard, calendar: isDemo ? SampleRoundCalendar() : EventReader())
        self.shelf = shelf ?? ShelfModel(preferences: preferences)
        agents = AgentsModel(preferences: preferences)
        self.system = system ?? SystemModel(preferences: preferences, speed: SpeedTest(defaults: isDemo ? nil : .standard))
        self.mirror = mirror ?? MirrorModel(preferences: preferences)
        connections = isDemo ? Connections(store: MemorySecretStore(), defaults: nil) : Connections(store: KeychainStore(), defaults: .standard, cli: GitHubCLI())
        tasks = TasksModel(connections: connections, preferences: preferences, folder: isDemo ? nil : NoteStore.defaultDirectory)
        pulls = PullsModel(connections: connections, preferences: preferences)
        self.clipboard = clipboard ?? ClipboardModel(preferences: preferences)
        clocks = ClocksModel(preferences: preferences)
        self.prompter = prompter ?? PrompterModel(preferences: preferences)
        quick = QuickModel(preferences: preferences)
        notes = NotesModel(preferences: preferences)
        self.tools = tools ?? ToolsModel(preferences: preferences)
        windows = WindowsModel(preferences: preferences, defaults: isDemo ? nil : .standard)
        devices = DevicesModel(preferences: preferences)
        capture = CaptureModel(preferences: preferences)
        countdown = CountdownModel(preferences: preferences)
        script = ScriptModel(preferences: preferences)
        hardware = HardwareMonitor(hud: hud, preferences: preferences)
        updates = UpdateModel(defaults: isDemo ? nil : .standard)
        wireAgenda()
        quick.clipboard = self.clipboard
        quick.shortcuts = self.tools.shortcuts
        quick.scenes = { [windows] in windows.scenes.commands }
        self.clipboard.translator = quick.translator
        quick.holdOpen = { [state] in state.holds += $0 ? 1 : -1 }
        self.calendar.writeNote = { [weak self] in self?.writeNote($0, known: $1) }
        self.calendar.countDown = { [weak self] in self?.countDown(to: $0) }
        guard !isDemo else { return }
        timerEndWatch = ChoiceWatch { [timer = self.timer] in timer.ended } onChange: { [weak self] in if $0 != nil { self?.timerEnded() } }
        timerWatch = ChoiceWatch { [timer = self.timer] in [timer.isRunning, timer.announcesEnd, timer.isWriting] } onChange: { [weak self] _ in self?.leave(.timer) }
        self.shelf.smaller.onRest = { [weak self] in self?.leave(.shelf) }
    }

    func model(for activity: ActivityID) -> any ActivityModel {
        switch activity {
        case .calendar: calendar
        case .weather: weather
        case .timer: timer
        case .shelf: shelf
        case .agents: agents
        case .system: system
        case .mirror: mirror
        case .tasks: tasks
        case .pulls: pulls
        case .clipboard: clipboard
        case .notes: notes
        case .clocks: clocks
        case .tools: tools
        case .windows: windows
        case .prompter: prompter
        case .script: script
        case .countdown: countdown
        case .capture: capture
        case .devices: devices
        }
    }

    /// One step back on the open page. False when Escape should close the panel.
    func escape() -> Bool {
        let shown = state.solo.map { [$0] } ?? [currentPage.left, currentPage.right].compactMap { $0 }
        return shown.contains { model(for: $0).escape() }
    }

    /// Tab goes through one tile before it reaches the next. A window passes its own state, so nothing it does reaches the notch.
    func view(for activity: ActivityID, size: ActivitySize, state window: NotchState? = nil) -> some View {
        tile(for: activity, size: size, state: window ?? state)
            .environment(\.component, activity)
            .appearance(preferences.values.appearanceOptions)
            .environment(\.reportFailure, openFeedback)
            .modifier(TileFocus(isFirst: window != nil || (state.solo ?? currentPage.left) == activity))
            .environment(\.component, activity).appearance(preferences.values.appearanceOptions)
    }

    @ViewBuilder
    private func tile(for activity: ActivityID, size: ActivitySize, state: NotchState) -> some View {
        switch activity {
        case .calendar: CalendarView(model: calendar, size: size)
        case .weather: WeatherView(model: weather, size: size)
        case .timer: TimerView(model: timer, size: size)
        case .shelf: ShelfView(model: shelf, state: state, size: size)
        case .agents: AgentsView(model: agents, size: size)
        case .system: SystemView(model: system, size: size)
        case .mirror: MirrorView(model: mirror, size: size)
        case .tasks: TasksView(model: tasks, state: state, size: size)
        case .pulls: PullsView(model: pulls, state: state, size: size)
        case .clipboard: ClipboardView(model: clipboard, state: state, size: size)
        case .notes: NotesView(model: notes, state: state, size: size)
        case .clocks: ClocksView(model: clocks, state: state, size: size)
        case .tools: ToolsView(model: tools, state: state, size: size)
        case .windows: WindowsView(model: windows, state: state, size: size)
        case .prompter: PrompterView(model: prompter, state: state, size: size)
        case .script: ScriptView(model: script, state: state, size: size)
        case .countdown: CountdownView(model: countdown, state: state, size: size)
        case .capture: CaptureView(model: capture, state: state, size: size)
        case .devices: DevicesView(model: devices, state: state, size: size, mac: devices.options.showsCharging ? hardware.charging : nil)
        }
    }

    /// A new view of an activity appears before the old one goes, so views are counted.
    func viewAppeared(_ activity: ActivityID) {
        viewCounts[activity, default: 0] += 1
        guard !isDemo else { return }
        if viewCounts[activity] == 1 {
            if !running.contains(activity), visiting.insert(activity).inserted { model(for: activity).start() }
            model(for: activity).setVisible(true)
        }
        // Asked for by name, alone in the notch or in its window. A page with its tile waits for Start.
        if activity == .mirror, state.solo == .mirror || standalone.open[.mirror] != nil { mirror.opened() }
        onAppear.removeValue(forKey: activity)?()
    }

    func viewDisappeared(_ activity: ActivityID) {
        viewCounts[activity, default: 1] -= 1
        guard viewCounts[activity] == 0, !isDemo else { return }
        model(for: activity).setVisible(false)
        leave(activity)
    }

    func isShown(_ activity: ActivityID) -> Bool { viewCounts[activity, default: 0] > 0 }

    /// Running without a place in the notch.
    func isVisiting(_ activity: ActivityID) -> Bool { visiting.contains(activity) }

    /// Runs a component that nothing shows, until its work is done. For shortcuts.
    func visit(_ activity: ActivityID) {
        guard !isDemo, !running.contains(activity), visiting.insert(activity).inserted else { return }
        model(for: activity).start()
    }

    /// Brings a component on screen from another one. The app sets it, for those that open in a window.
    @ObservationIgnored lazy var bring: (ActivityID) -> Void = { [weak self] in self?.present($0) }

    func writeNote(_ heading: String, known: [String]) {
        showNotes { $0.open(heading: heading, known: known) }
    }

    /// Countdowns says what came of it.
    func countDown(to wish: CountdownWish) {
        visit(.countdown)
        countdown.add(wish)
        bring(.countdown)
    }

    /// Brings Notes on screen, ready to type in the note that `choose` opens.
    func showNotes(_ choose: (NotesModel) -> Void) {
        visit(.notes)
        choose(notes)
        let type: () -> Void = { [notes] in Task { await notes.takeKeyboard() } }
        if isShown(.notes) { type() } else { onAppear[.notes] = type }
        bring(.notes)
    }

    /// Not in the notch, a timer has no place of its own to say that it is over.
    private func timerEnded() {
        if isVisiting(.timer) { announceTimerEnd() }
    }

    /// Stops a component that was only here for a visit, once nothing shows it and its work is done.
    func leave(_ activity: ActivityID) {
        guard !isShown(activity), !hasUnfinishedWork(activity), visiting.remove(activity) != nil else { return }
        model(for: activity).stop()
    }

    /// A timer still has to ring and the Mac has to stay awake after the window they were started in is closed.
    private func hasUnfinishedWork(_ activity: ActivityID) -> Bool {
        switch activity {
        case .timer: timer.isRunning || timer.announcesEnd || timer.isWriting
        case .tools: tools.awake.session != nil || tools.keyboard.isLocked
        case .system: system.speed.isRunning
        case .shelf: shelf.smaller.isWorking || shelf.smaller.justDone != nil
        default: false
        }
    }

    func showsWhileClosed(_ activity: ActivityID) -> Binding<Bool> {
        Binding { self.preferences.values.showsWhileClosed(activity) } set: { self.preferences.values.setShowsWhileClosed(activity, $0) }
    }

    var visibleHUD: HUDEvent? {
        guard let event = hud.current else { return nil }
        return [.power, .limit, .paste].contains(event.kind) || preferences.values.showsLevels ? event : nil
    }

    var compactItems: [CompactItem] {
        // A download is there only while somebody waits for it, so it needs no place of its own.
        let items = ([.shelf] + preferences.values.compactOrder).compactMap { model(for: $0).compact }
        let urgent = items.filter(\.needsAttention), live = items.filter { !$0.needsAttention && $0.isLive }
        // A call and the end of a timer are news for minutes, with a button. A session can wait for hours.
        return urgent.filter { $0.activity != .agents } + urgent.filter { $0.activity == .agents } + live + items.filter { !$0.needsAttention && !$0.isLive }
    }

    func start() {
        agents.warn = { [alerts] in alerts.say($0.event, for: 6) }
        // Headphones that connect answer what the person just did.
        devices.warn = { [hud, alerts] in $0.reason == .low ? alerts.say($0.event, for: 4) : hud.show($0.event, for: 4) }
        devices.missed = { [hud] in hud.show(HUDEvent(kind: .limit, symbol: $0.device.symbol, tint: Theme.orange, level: nil, text: "Could not connect"), for: 4) }
        clipboard.warnBlocked = { [hud] in hud.show(HUDEvent(kind: .limit, symbol: "lock.fill", tint: Theme.orange, level: nil, text: "Copies blocked"), for: 6) }
        clipboard.say = { [hud] in hud.show($0, for: 3) }
        Paster.onlyCopied = { [hud] in hud.show(.onlyCopied, for: 3) }
        pulls.warn = { [alerts] in alerts.say($0, for: 6) }
        // An end is news for a moment, so it is not kept for later.
        calendar.warn = { [weak self, hud] in if self?.holdsAlerts == false { hud.show($0, for: 6) } }
        countdown.warn = { [alerts] in alerts.say($0, for: 6) }
        timer.warn = { [alerts] in alerts.say($0, for: 6) }
        tasks.startFocus = { [weak self] in self?.focus(on: $0) }
        system.speed.ended = { [weak self] in self?.speedTestEnded($0) }
        tools.keyboard.ended = { [weak self] in self?.keyboardUnlocked() }
        capture.reveal = { [weak self] in self?.reveal(.capture) }
        capture.announce = { [hud] event, seconds in
            hud.show(event, for: seconds)
            AccessibilityNotification.Announcement(event.text).post()
        }
        tools.shortcuts.say = { [hud] in
            let event = HUDEvent($0, $1)
            hud.show(event, for: 4)
            AccessibilityNotification.Announcement([event.leading, event.text].compactMap { $0 }.joined(separator: ". ")).post()
        }
        windows.scenes.say = { [hud] name, notice in
            hud.show(notice.event(name), for: 4)
            AccessibilityNotification.Announcement([name, notice.text].compactMap { $0 }.joined(separator: ". ")).post()
        }
        connectComponents()
        meetingAlerts.start()
        syncRunning()
        resumeTimer()
        quick.start()
        // Slow to set up, so the island is drawn first.
        Task { hardware.start() }
    }

    /// A timer without a place in the notch goes on after a restart, or says when it ended.
    func resumeTimer() {
        guard timer.wasRunning else { return }
        visit(.timer)
        leave(.timer)
    }

    /// What one component does because of another.
    private func connectComponents() {
        alertWatch = ChoiceWatch { [weak self] in [self?.holdsAlerts == true, self?.state.phase == .open] } onChange: { [alerts] in
            (alerts.isHolding, alerts.isCovered) = ($0[0], $0[1])
        }
        callWatch = ChoiceWatch { [calendar] in calendar.comingCall != nil } onChange: { [weak self] in if $0 { self?.lookForCamera() } }
        let switcher = SetupSwitcher(preferences: preferences, isBusy: { [state] in state.phase == .open }) { [hud] setup in
            hud.show(HUDEvent(kind: .limit, symbol: SettingsSection.setups.symbol, tint: Theme.primary, level: nil, text: NextEvent.short(setup.name)), for: 2)
            AccessibilityNotification.Announcement("\(setup.name) is in use.").post()
        }
        switcher.start()
        setupSwitcher = switcher
    }

    /// Starts components the user added and stops the ones they removed.
    func syncRunning() {
        let wanted = withObservationTracking { preferences.values.running } onChange: { [weak self] in
            Task { @MainActor in self?.syncRunning() }
        }
        wanted.subtracting(running).subtracting(visiting).forEach { model(for: $0).start() }
        visiting.subtract(wanted)
        // Taken out of the notch while still on screen, it runs until it leaves. Another setup must not silence a timer, let the Mac sleep or give up a file.
        for activity in running.subtracting(wanted) {
            if isShown(activity) || hasUnfinishedWork(activity) { visiting.insert(activity) } else { model(for: activity).stop() }
        }
        running = wanted
    }

    func loadDemo() {
        ActivityID.allCases.forEach { model(for: $0).loadDemo() }
        quick.loadDemo()
        state.hasFreeCamera = true
        hardware.loadDemo()
    }
}
