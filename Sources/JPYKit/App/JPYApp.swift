import AppKit
import EventKit
import SwiftUI

@MainActor
public enum JPYApp {
    private static var delegate: AppDelegate?

    /// `--render <dir>` writes every screen as PNG with sample data, `--film <dir>` every frame of its movements. `--icon <dir>` writes the app iconset, `--disk-image <dir>` the picture behind the disk image.
    public nonisolated static func run(arguments: [String]) {
        ClipboardImageReader.answer(arguments)
        CaptureReader.answer(arguments)
        TableReader.answer(arguments)
        ShelfSmallerProcess.answer(arguments)
        // Info.plist sets it for the memory of jpy, which has read it by now. The commands of a Script component run without it.
        unsetenv("MallocSpaceEfficient")
        Task.detached(priority: .userInitiated, operation: wakeSystemServices)
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            if let index = arguments.firstIndex(of: "--film"), arguments.indices.contains(index + 1) {
                Film.record(to: URL(fileURLWithPath: arguments[index + 1]))
                return
            }
            if let index = arguments.firstIndex(of: "--render"), arguments.indices.contains(index + 1) {
                Renderer.renderScenes(to: URL(fileURLWithPath: arguments[index + 1]))
                return
            }
            if let index = arguments.firstIndex(of: "--icon"), arguments.indices.contains(index + 1) {
                Renderer.renderIconset(to: URL(fileURLWithPath: arguments[index + 1]))
                return
            }
            if let index = arguments.firstIndex(of: "--disk-image"), arguments.indices.contains(index + 1) {
                Renderer.renderDiskImage(to: URL(fileURLWithPath: arguments[index + 1]))
                return
            }
            var report: LaunchReport?
            if let index = arguments.firstIndex(of: "--measure"), arguments.indices.contains(index + 1) {
                report = LaunchReport(home: arguments[index + 1])
                guard report != nil else { return print("Run scripts/measure.sh. It uses an empty home folder.") }
            }
            Clipboard.isLive = true
            ClipboardImageReader.helper = Bundle.main.executableURL
            let isDemo = arguments.contains("--demo")
            // Before anything is read, so what an older copy saves last is what this one starts with.
            if !isDemo, report == nil { SingleInstance.replaceOlder(with: .current) }
            let delegate = AppDelegate(isDemo: isDemo, report: report)
            self.delegate = delegate
            app.delegate = delegate
            app.run()
        }
    }

    /// The first question to each of these waits for another process. Asked here, that wait does not hold up the main thread.
    private nonisolated static func wakeSystemServices() async {
        async let calendar = EKEventStore.authorizationStatus(for: .event)
        async let sound = AudioOutput.defaultDevice
        async let access: Void = AccessMemory.wake()
        _ = await (calendar, sound, access)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let services: Services
    var notch: NotchController?
    private var hotKeys: HotKeyCenter?
    private var clicker: ClickerKeys?
    private var statusItem: NSStatusItem?
    private let updateItem = NSMenuItem(title: "", action: #selector(openRelease), keyEquivalent: "")
    private let accessItem = NSMenuItem(title: "\(AppAccess.system.name) Is Off…", action: #selector(openAccess), keyEquivalent: "")
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var feedback: (model: FeedbackModel, window: FeedbackWindow)?
    private let settings = SettingsNavigation()
    private let report: LaunchReport?
    /// A link can start jpy, and arrives before anything is ready.
    private var waitingLinks: [URL]? = []
    /// Another copy was here first, so it gets the links.
    private var isLeaving = false
    private var relay: LinkRelay?
    private let quitWait = QuitWait()

    init(isDemo: Bool, report: LaunchReport? = nil, services: Services? = nil) {
        self.report = report
        self.services = services ?? Services(preferences: Preferences(defaults: isDemo ? nil : .standard), isDemo: isDemo)
        report?.mark("models made")
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(quitAsked), forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEQuitApplication))
    }

    @objc private func quitAsked(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        QuitReason.clearTheWay(for: event, windows: NSApp.windows)
        NSApp.terminate(nil)
        // Only a quit that was called off gets here. Whoever asked has to know.
        reply.setParam(NSAppleEventDescriptor(int32: Int32(userCanceledErr)), forKeyword: AEKeyword(keyErrorNumber))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        report?.beginTurn()
        report?.mark("app ready")
        if !services.isDemo, report == nil {
            if let first = SingleInstance.alreadyRunning() {
                isLeaving = true
                return SingleInstance.handOver(to: first, links: waitingLinks ?? [])
            }
            SingleInstance.remember()
            if InstallOffer.makeIfDue() { return }
        }
        if !services.isDemo {
            AppFolder.makePrivate()
            AppFolder.keepBeforeOlder(than: .current, preferences: UserDefaults.standard.data(forKey: Preferences.key))
            services.updates.followChoice(in: services.preferences)
        }
        // Asked first, because starting a component can save preferences.
        let saved = UserDefaults.standard.data(forKey: Preferences.key)
        let isNew = !services.isDemo && Welcome.isDue(hasSeen: UserDefaults.standard.object(forKey: Welcome.seenKey) as? Bool, savedPreferences: saved)
        // A page that says "Codex not found" helps nobody who never heard of it.
        if isNew, report == nil, saved == nil, !AgentPaths.standard.isUsed { services.preferences.values.remove(.agents) }
        if services.isDemo { services.loadDemo() }
        let notch = NotchController(services: services) { [weak self] in self?.showSettings($0) }
        self.notch = notch
        if let report {
            report.mark("windows made")
            report.draw(notch.islands.values.map(\.panel))
            startTheRest()
            return report.printWhenIdle()
        }
        // Nothing is kept before Welcome said so.
        services.clipboard.isWaiting = isNew
        notch.start()
        // Everything below can wait until the island is on screen.
        CATransaction.flush()
        startTheRest()
        let hotKeys = HotKeyCenter { [weak self] in self?.perform($0) }
        self.hotKeys = hotKeys
        syncShortcuts()
        clicker = ClickerKeys(wants: { [services] in services.prompter.wantsClicker }) { [services] key in
            let state = services.standalone.open[.prompter]?.state ?? services.state
            key == .next ? services.prompter.next(holding: state) : services.prompter.back()
        }
        services.openFeedback = { [weak self] in self?.showFeedback($0) }
        services.quick.perform = { [weak self] in self?.perform($0) }
        services.quick.act = { [weak self] action in
            guard let self else { return }
            if services.perform(action) { return self.notch?.close() ?? () }
            services.state.solo = action.activity
            services.state.tall = nil
        }
        let pause: (Bool) -> Void = { [weak self] paused in
            guard let self else { return }
            paused ? hotKeys.set([:]) : applyShortcuts()
        }
        services.reveal = { [weak self] in self?.reveal($0) }
        services.quick.pauseShortcuts = pause
        services.quick.say = { [hud = services.hud] in hud.show(HUDEvent(kind: .paste, symbol: $1 ? "checkmark.circle.fill" : "exclamationmark.circle.fill", tint: $1 ? Theme.green : Theme.orange, text: $0), for: 3) }
        services.quick.editInSettings = { [weak self] in
            self?.notch?.close()
            self?.showSettings(.search)
        }
        services.windows.pauseShortcuts = pause
        services.capture.pauseShortcuts = pause
        services.capture.closePanel = { [weak self] in self?.notch?.close() }
        services.capture.openSettings = { [weak self] in self?.showSettings(.component(.capture)) }
        services.standalone.customize = { [weak self] in self?.showSettings(.component($0)) }
        services.clipboard.saveSnippet = { [quick = services.quick] in quick.addSnippet(name: $0, text: $1) }
        services.bring = { [weak self] activity in
            guard let self else { return }
            let isWindow = services.standalone.open[activity] != nil || services.preferences.values.place(of: activity) == .window
            if !isWindow, services.state.phase == .open { return services.present(activity) }
            if isWindow { notch.close() }
            reveal(activity)
        }
        services.tasks.openConnections = { [weak self] in self?.showSettings(.connections) }
        services.pulls.openConnections = { [weak self] in self?.showSettings(.connections) }
        services.script.openSettings = { [weak self] in self?.showSettings(.component(.script)) }
        services.weather.openSettings = { [weak self] in self?.showSettings(.component(.weather)) }
        services.agents.openSettings = { [weak self] in self?.showSettings(.component(.agents)) }
        if isNew { showWelcome() }
        let links = waitingLinks ?? []
        waitingLinks = nil
        application(NSApp, open: links)
        if !services.isDemo { relay = LinkRelay { [weak self] link in self?.application(NSApp, open: [link]) } }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if isLeaving { return LinkRelay.pass(on: urls) }
        guard waitingLinks == nil else { return waitingLinks! += urls }
        quitWait.callOff()
        urls.compactMap(ActivityID.init(link:)).forEach { services.standalone.show($0) }
    }

    /// One thing at a time, with a pause in between, so a click or a frame never waits for all of it.
    private func startTheRest() {
        let isDemo = services.isDemo
        let steps: [(String, () -> Void)] = [
            ("components started", { [services] in if !isDemo { services.start() } }),
            ("menu bar icon", { [self] in if report == nil { installStatusItem() } }),
            ("menu", { [self] in installMainMenu() }),
            ("access checked", { if !isDemo { AccessMemory.shared.refresh() } }),
            ("rests removed", { [services] in if !isDemo { Task { await services.shelf.smaller.tidy() } } }),
        ]
        Task {
            for (name, step) in steps {
                try? await Task.sleep(for: .milliseconds(1))
                step()
                report?.mark(name)
            }
        }
    }

    private func showWelcome() {
        UserDefaults.standard.set(false, forKey: Welcome.seenKey)
        let model = WelcomeModel(services: services)
        let window = WelcomeWindow.make(WelcomeView(model: model) { [weak self] in self?.welcomeWindow?.close() })
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                UserDefaults.standard.set(true, forKey: Welcome.seenKey)
                model.leave()
                self?.welcomeWindow = nil
            }
        }
        welcomeWindow = window
        bringForward(window)
    }

    private func bringForward(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Somebody may have changed the shortcut in the other app and come back.
    func applicationDidBecomeActive(_ notification: Notification) {
        if hotKeys?.unavailable.isEmpty == false { applyShortcuts() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        services.preferences.flush()
        feedback?.model.save()
        ScriptRunner.commands.endAll()
        services.capture.callOff()
        // Notices an answer given since the start, for after the next update.
        if notch != nil, !services.isDemo { AccessMemory.shared.refresh() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if !services.isDemo { AccessMemory.shared.refresh() }
        updateItem.isHidden = services.updates.available == nil
        updateItem.title = services.updates.available.map { "Version \($0.version) Is Out" } ?? ""
        accessItem.isHidden = !AccessMemory.shared.isForgotten
    }

    @objc private func openRelease() { services.updates.available.map { _ = NSWorkspace.shared.open($0.page) } }
    @objc private func openAccess() {
        let alert = NSAlert()
        alert.messageText = "jpy lost \(AppAccess.system.name)"
        alert.informativeText = AccessMemory.explanation
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not now")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(AccessMemory.settingsPage) }
    }

    /// A task on its way gets a moment to arrive. Out of sight, because for the person jpy has quit.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Left open out of sight, it would keep Escape from every other app until the end.
        notch?.close()
        services.meetingAlerts.dismiss()
        guard services.tasks.prepareToQuit() else { return .terminateNow }
        let panels: [NSWindow] = (notch?.islands.values.map(\.panel) ?? []) + services.standalone.open.values.map(\.panel)
        let shown = (panels + [settingsWindow, welcomeWindow, feedback?.window].compactMap { $0 }).filter(\.isVisible)
        shown.forEach { $0.orderOut(nil) }
        quitWait.begin(isFinal: QuitReason.endsSession(NSAppleEventManager.shared().currentAppleEvent)) { [services] in await services.tasks.settle(within: .seconds(4)) } answer: { quits in
            if !quits { shown.forEach { $0.orderFrontRegardless() } }
            sender.reply(toApplicationShouldTerminate: quits)
        }
        return .terminateLater
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if quitWait.callOff() { return false }
        // Without a Dock icon, this is the way back to a Welcome that went behind other windows.
        if let welcomeWindow { bringForward(welcomeWindow) } else { openSettings() }
        return false
    }

    private func syncShortcuts() {
        withObservationTracking {
            _ = services.preferences.values
        } onChange: { [weak self] in
            Task { @MainActor in self?.syncShortcuts() }
        }
        applyShortcuts()
    }

    private func applyShortcuts() {
        guard let hotKeys else { return }
        let values = services.preferences.values
        hotKeys.set(Dictionary(values.shortcutActions.compactMap { action in values.activeShortcut(action).map { (action, $0) } }) { first, _ in first })
        services.quick.unavailableShortcuts = hotKeys.unavailable
        let system = hotKeys.unavailable.isEmpty ? [] : ShortcutRules.systemShortcuts()
        services.quick.freeShortcuts = Dictionary(uniqueKeysWithValues: hotKeys.unavailable.compactMap { action in
            values[shortcut: action].map { (action, ShortcutRules.free(insteadOf: $0, others: values.namedShortcuts(except: action), system: system, isTaken: ShortcutRules.isTaken)) }
        })
        services.windows.unavailableShortcuts = Set(WindowAction.allCases.filter { hotKeys.unavailable.contains(.window($0)) })
        services.capture.unavailableShortcuts = Set(CaptureAction.allCases.filter { hotKeys.unavailable.contains(.capture($0)) })
    }

    private func perform(_ action: HotKeyCenter.Action) {
        switch action {
        case .quick: notch?.toggle(.quick)
        case .clipboard: notch?.toggle(.clipboard)
        case .pasteNext: services.clipboard.pasteNext(with: paster) { [hud = services.hud] in hud.show($0, for: 3) }
        case .result(let id):
            switch services.quick.runShortcut(id, paster: paster) {
            case .done: break
            case .asks: if services.state.phase == .open, services.state.tall == .quick { services.quick.askWaiting() } else { notch?.toggle(.quick) }
            case .says(let text): services.quick.say(text, true)
            }
        case .window(let action): if !services.windows.performShortcut(action) { showAccess(.windows) }
        case .capture(let action): if !services.capture.perform(action) { showAccess(.capture) }
        case .component(let activity): services.standalone.toggle(activity)
        case .act(let action): run(action)
        }
    }

    /// For shortcuts, which can be pressed while the notch is open or closed.
    private var paster: Paster {
        Paster(preferences: services.preferences) { [weak self] in
            self?.notch?.close()
            self?.services.standalone.releaseKeyboard()
        }
    }

    private func run(_ action: GlobalAction) {
        Task { await services.run(action) { [weak self] in self?.reveal($0) } }
    }

    /// The keyboard stays with the app in front, which may be the slides or the recorder.
    private func reveal(_ activity: ActivityID) {
        if services.standalone.open[activity] != nil || services.preferences.values.place(of: activity) == .window {
            return services.standalone.show(activity, takingKeyboard: false)
        }
        services.state.tall = nil
        // Coming from another display closes the panel there, which forgets what it showed.
        notch?.open(takingKeyboard: false)
        services.state.solo = activity
    }

    /// Without permission nothing can happen, so show the tile that asks for it.
    private func showAccess(_ activity: ActivityID) {
        notch?.open()
        services.state.solo = activity
        services.state.tall = nil
    }

    private func perform(_ command: QuickCommand) {
        let state = services.state
        switch command {
        case .open(let activity, .window):
            notch?.close()
            services.standalone.show(activity)
        case .open(let activity, .notch):
            state.solo = activity
            state.tall = nil
        case .clipboard:
            state.tall = .clipboard
        case .settings:
            showSettings(.general)
        case .library:
            showSettings(.library)
        case .feedback:
            showFeedback(nil)
        case .window(let action):
            if services.windows.perform(action) { return notch?.close() ?? () }
            showAccess(.windows)
        case .capture(let action):
            if !services.capture.perform(action) { showAccess(.capture) }
        case .act(let action):
            // The notch shows what happened once it is closed.
            if ![.script, .today, .speedTest].contains(action) { notch?.close() }
            run(action)
        case .setup(let id, _):
            services.preferences.values.switchTo(id)
            notch?.close()
        case .saveScene:
            (state.solo, state.tall) = (.windows, nil)
            services.windows.scenes.startNaming()
        case .scene(let id, _):
            if services.windows.scenes.bringBack(id) { return notch?.close() ?? () }
            showAccess(.windows)
        case .undoScene:
            services.windows.scenes.undo()
            notch?.close()
        case .lockScreen, .sleep, .emptyClipboard, .quit, .restart, .end, .ejectDisks, .volume, .output, .connect:
            // Search does these itself.
            break
        }
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = ImageRenderer(content: Mark().fill(.black).frame(width: 18, height: 18)).drawn().map { NSImage(cgImage: $0, size: NSSize(width: 18, height: 18)) }
        icon?.isTemplate = true
        item.button?.image = icon
        item.button?.setAccessibilityLabel("jpy")
        let menu = NSMenu()
        menu.delegate = self
        for item in [updateItem, accessItem] {
            item.target = self
            item.isHidden = true
            menu.addItem(item)
        }
        menu.addItem(withTitle: "Open jpy", action: #selector(openPanel), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Search", action: #selector(openQuick), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Clipboard History", action: #selector(openClipboard), keyEquivalent: "").target = self
        let setups = menu.addItem(withTitle: "Setups", action: nil, keyEquivalent: "")
        setups.submenu = SetupMenu(preferences: services.preferences) { [weak self] in self?.showSettings(.setups) }
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        let help = NSMenu()
        help.addItem(withTitle: "Report a Bug…", action: #selector(reportBug), keyEquivalent: "").target = self
        help.addItem(withTitle: "Suggest an Idea…", action: #selector(suggestIdea), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Help", action: nil, keyEquivalent: "").submenu = help
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit jpy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    /// An accessory app has no menu bar, but text fields still need these shortcuts.
    private func installMainMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(item)
        NSApp.mainMenu = main
    }

    @objc private func openQuick() { notch?.toggle(.quick) }
    @objc private func openClipboard() { notch?.toggle(.clipboard) }
    @objc private func openPanel() { notch?.open() }

    @objc private func openSettings() { showSettings(settings.section) }
    @objc private func reportBug() { showFeedback(nil, as: .bug) }
    @objc private func suggestIdea() { showFeedback(nil, as: .idea) }

    private func showFeedback(_ failure: String?, as kind: FeedbackKind? = nil) {
        notch?.close()
        if feedback == nil {
            var world = FeedbackModel.World()
            if !services.isDemo { world.details = { [services] in .current(services.preferences.values) } }
            world.drawPanel = { [services] in await FeedbackPicture.draw(like: services) }
            let folder = services.isDemo ? URL.temporaryDirectory.appending(path: "jpy-demo-feedback") : FeedbackStore().folder
            let model = FeedbackModel(store: FeedbackStore(folder: folder), world: world)
            feedback = (model, FeedbackWindow(model: model))
        }
        guard let feedback else { return }
        feedback.model.opened()
        if let failure { feedback.model.begin(failure) }
        if let kind, feedback.model.draft.isEmpty { feedback.model.kind = kind }
        bringForward(feedback.window)
    }

    private func showSettings(_ section: SettingsSection) {
        notch?.close()
        settings.section = section
        if settingsWindow?.contentView == nil {
            let window = SettingsWindow(services: services, navigation: settings)
            if let frame = settingsWindow?.frame { window.setFrame(frame, display: false) }
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
