import AppKit
import SwiftUI

/// Draws real views off screen, so the interface can be checked without a display or permissions.
@MainActor
enum Renderer {
    static func renderScenes(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        func island(_ name: String, height: CGFloat = 240, _ configure: (Services) -> Void) {
            let services = demoServices()
            configure(services)
            let view = NotchRootView(services: services)
                .frame(width: 760, height: height)
                .background(alignment: .top) { Desktop() }
            write(view, size: CGSize(width: 760, height: height), to: folder.appending(path: "\(name).png"))
        }

        island("closed-idle", height: 60) { $0.preferences.values.compactOrder = [] }
        island("closed-one", height: 60) { $0.preferences.values.compactOrder = [.timer] }
        island("closed-two", height: 60) { _ in }
        // On a display without a camera, with nothing to show.
        for look in Look.allCases {
            island("closed-tucked-\(look.rawValue)", height: 60) {
                ($0.preferences.values.compactOrder, $0.preferences.values.appearanceOptions) = ([], look.options)
                $0.state.metrics = NotchMetrics(notchWidth: 180, height: 30, hasNotch: false, isFloating: look.options.outline == .floating, tucksAway: true)
            }
        }
        island("closed-landing", height: 90) { $0.state.landing = 1 }
        for activity in ActivityID.closedChoices {
            island("closed-\(activity.rawValue)", height: 60) { $0.preferences.values.compactOrder = [activity] }
        }
        for (name, event) in HardwareMonitor.demoEvents {
            island("hud-\(name)", height: 60) { $0.preferences.values.replacesSystemAlerts = true; $0.hud.show(event, for: 60) }
        }
        let charge = PowerReading(battery: BatteryStatus(level: 0.64, isCharging: true), isPluggedIn: true, charger: ChargerDetails(watts: 140, fullAt: Date(timeIntervalSince1970: 1_791_996_600)))
        island("hud-power-full", height: 60) { $0.hud.show(HardwareMonitor.powerEvent(charge), for: 60) }
        island("hud-limit", height: 60) { $0.hud.show(LimitAlert(source: .claude, reason: .runsOut, remaining: 0.12).event, for: 60) }
        for index in PreferenceValues().pages.indices {
            island("page-\(index + 1)") { $0.state.phase = .open; $0.state.pageIndex = index }
        }
        island("quick", height: 440) { $0.state.phase = .open; $0.state.tall = .quick }
        island("quick-connect", height: 440) { $0.state.phase = .open; $0.state.tall = .quick; $0.quick.query = "connect" }
        island("clipboard", height: 440) { $0.state.phase = .open; $0.state.tall = .clipboard }
        island("clipboard-chosen", height: 440) { services in
            (services.state.phase, services.state.tall) = (.open, .clipboard)
            // The browser starts afresh when it appears.
            Task { services.clipboard.finder.choose(to: services.clipboard.finder.index + 2) }
        }
        for look in Look.allCases {
            let scenes: [(String, @MainActor (ClipboardModel, Paster) -> Void)] = [
                ("marked", { model, paster in [.mark, .move(2), .mark, .move(1)].forEach { model.perform($0, with: paster) } }),
                ("forms", { model, paster in
                    model.finder.filter = .colors
                    model.perform(.forms, with: paster)
                }),
                ("joined", { model, paster in [.extend(2), .forms, .move(3)].forEach { model.perform($0, with: paster) } }),
                ("close", { model, _ in model.finder.query = "turnaruond" }),
            ]
            for (name, change) in scenes {
                island("clipboard-\(name)-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .clipboard)
                    let paster = Paster(preferences: services.preferences) {}
                    Task { change(services.clipboard, paster) }
                }
            }
        }
        island("clipboard-offer", height: 440) { services in
            (services.state.phase, services.state.tall) = (.open, .clipboard)
            services.clipboard.isTrusted = { false }
            services.preferences.values.clipboardOptions.pasteOffer = .due
        }
        island("hud-copied", height: 60) { $0.hud.show(.onlyCopied, for: 60) }
        island("many-pages") { services in
            services.state.phase = .open
            [ActivityID.tasks, .notes, .clocks, .clipboard, .tools, .pulls, .script, .prompter].forEach { services.preferences.values.add($0) }
            services.state.pageIndex = 4
        }
        for activity in ActivityID.allCases {
            island("solo-\(activity.rawValue)") { $0.state.phase = .open; $0.state.solo = activity }
        }
        // Before there is anything to show.
        for activity in ActivityID.allCases {
            for size in [ActivitySize.half, .full] {
                let services = emptyServices(), width = size == .half ? Theme.halfWidth : Theme.fullWidth
                write(services.view(for: activity, size: size).frame(width: width, height: Theme.contentHeight).padding(Theme.margin).foregroundStyle(Theme.primary).background(Theme.ink).environment(\.colorScheme, .dark),
                      size: CGSize(width: width + Theme.margin * 2, height: Theme.contentHeight + Theme.margin * 2), to: folder.appending(path: "empty-\(size == .half ? "half" : "full")-\(activity.rawValue).png"))
            }
        }
        for isHalf in [true, false] {
            func calendar(_ name: String, _ show: (CalendarModel) -> Void) {
                island("calendar-\(name)\(isHalf ? "-half" : "")") { services in
                    services.state.phase = .open
                    if isHalf { services.state.pageIndex = 0 } else { services.state.solo = .calendar }
                    show(services.calendar)
                }
            }
            calendar("month") { $0.toggleMonth() }
            calendar("event") { $0.showDemoEvent() }
            calendar("event-later") { $0.move(by: 2); $0.open($0.agenda()?.first?.events.first) }
        }
        for isHalf in [true, false] {
            func weather(_ name: String, _ show: (Services) -> Void) {
                island("weather-\(name)\(isHalf ? "-half" : "")") { services in
                    services.state.phase = .open
                    if isHalf { services.state.pageIndex = 0 } else { services.state.solo = .weather }
                    // The second place has rain on the way.
                    services.weather.selectPlace(services.weather.places[1])
                    services.preferences.values.weatherOptions.details = WeatherDetail.allCases
                    show(services)
                }
            }
            weather("rain") { _ in }
            weather("daily") { $0.preferences.values.weatherOptions.period = .daily; $0.preferences.values.temperatureUnit = .fahrenheit }
            weather("places") { $0.weather.list = .places }
            weather("details") { $0.weather.list = .details }
        }
        for isHalf in [true, false] {
            island("agents-recent\(isHalf ? "-half" : "")") { services in
                services.preferences.values.agentsOptions.hero = .sessions
                services.preferences.values.pages = [Page(left: .agents, right: isHalf ? .calendar : nil)]
                services.state.phase = .open
            }
        }
        for isHalf in [true, false] {
            func agents(_ name: String, first: AgentTool = .codex, chart: AgentsOptions.Chart = .days, _ show: (AgentsModel) -> Void = { _ in }) {
                island("agents-\(name)\(isHalf ? "-half" : "")") { services in
                    services.preferences.values.agentsOptions.moveFirst(first)
                    services.preferences.values.agentsOptions.chart = chart
                    services.preferences.values.pages = [Page(left: .agents, right: isHalf ? .calendar : nil)]
                    services.state.phase = .open
                    show(services.agents)
                }
            }
            agents("projects", first: .claude, chart: .projects)
            agents("accounts", first: .claude) { $0.showDemoAccounts(["Private", "Work"]) }
            agents("many-accounts", first: .claude) { $0.showDemoAccounts(["Private account", "Work in Hamburg", "Volunteering"]) }
            agents("waiting") { $0.showDemoWaiting() }
            island("agents-states\(isHalf ? "-half" : "")") { services in
                services.preferences.values.pages = [Page(left: .agents, right: isHalf ? .calendar : nil)]
                services.state.phase = .open
                services.agents.showDemoStates()
            }
            agents("waiting-long", first: .claude) { $0.showDemoWaiting(in: "Benutzeroberfläche-Überarbeitung-Kundenverwaltung") }
            agents("reached") { $0.showDemoReached() }
            agents("risk", first: .claude, chart: .projects) { $0.showDemoReached() }
        }
        island("closed-agents-waiting", height: 60) { $0.preferences.values.compactOrder = [.agents]; $0.agents.showDemoWaiting() }
        island("closed-agents-reached", height: 60) { $0.preferences.values.compactOrder = [.agents]; $0.agents.showDemoReached() }
        island("hud-limit-back", height: 60) { $0.hud.show(LimitAlert(source: .codex, reason: .back, remaining: 1).event, for: 60) }
        island("hud-checks", height: 60) { services in
            var notices = CheckNotices()
            _ = notices.next([PullLists.sample(90, "", .running)])
            notices.next([PullLists.sample(90, "", .passing)]).map { services.hud.show($0, for: 60) }
        }
        for isHalf in [true, false] {
            func script(_ name: String, _ show: (PrompterModel) -> Void) {
                island("prompter-\(name)\(isHalf ? "-half" : "")") { services in
                    services.state.phase = .open
                    if isHalf {
                        services.preferences.values.pages = [Page(left: .prompter, right: .timer)]
                        services.state.pageIndex = 0
                    } else { services.state.solo = .prompter }
                    show(services.prompter)
                }
            }
            script("reading") { $0.showDemoReading() }
            script("end") { $0.showDemoTake() }
            script("skipped") { $0.showDemoTake(); $0.showSkipped() }
            for (name, talks) in [("waits", false), ("talks", true)] { script(name) { $0.setScrolling(.speaking); $0.showDemoTalk(talks) } }
            script("no-language") { $0.showDemoProblem(.languageMissing("Nepali")) }
            script("no-microphone") { $0.showDemoProblem(.microphoneDenied) }
        }
        for isHalf in [true, false] {
            func desk(_ name: String, _ activity: ActivityID, _ show: (Services) -> Void) {
                island("\(name)\(isHalf ? "-half" : "")") { services in
                    services.state.phase = .open
                    if isHalf { services.preferences.values.pages = [Page(left: activity, right: .timer)] } else { services.state.solo = activity }
                    show(services)
                }
            }
            func capture(_ name: String, _ show: (CaptureModel) -> Void) { desk("capture-\(name)", .capture) { show($0.capture) } }
            capture("pictures") { $0.loadDemo(reading: nil) }
            capture("link") { $0.loadDemo(reading: CaptureDemo.link) }
            capture("long") { $0.loadDemo(reading: CaptureDemo.long) }
            capture("long-link") { $0.loadDemo(reading: CaptureDemo.longLink) }
            capture("table") { $0.loadDemo(reading: CaptureDemo.table) }
            capture("table-copied") { $0.loadDemo(reading: CaptureDemo.table, table: .copied(rows: 1204, columns: 12, holdsFormulas: false)) }
            capture("table-formula") { $0.loadDemo(reading: CaptureDemo.table, table: .copied(rows: 4, columns: 3, holdsFormulas: true)) }
            capture("loading") { $0.loadDemo(reading: nil, phase: .reading) }
            capture("not-saved") { $0.loadDemo(reading: nil, problem: .notSaved) }
            for look in Look.allCases { desk("capture-look-\(look.rawValue)", .capture) { $0.preferences.values.appearanceOptions = look.options; $0.capture.loadDemo(reading: CaptureDemo.link) } }
            capture("empty") { $0.loadDemo(reading: nil, isEmpty: true) }
            capture("permission") { $0.loadDemo(reading: nil, needsPermission: true) }
            capture("failed") { $0.loadDemo(reading: nil, problem: .noText, last: .text) }
            capture("countdown") { $0.preferences.values.captureOptions.delay = 5; $0.loadDemo(reading: nil, phase: .waiting(4)) }
            desk("tools-switches", .tools) { $0.preferences.values.toolsOptions.tools = [.darkMode, .desktopIcons, .awake] }
            desk("tools-six", .tools) { $0.preferences.values.toolsOptions.tools = [.awake, .darkMode, .desktopIcons, .microphone, .output, .color] }
            desk("windows-first", .windows) { _ in }
            func scenes(_ name: String, _ show: @escaping (ScenesModel) -> Void) { desk("scenes-\(name)", .windows) { show($0.windows.scenes) } }
            scenes("list") { $0.showDemo(nil) }
            scenes("placed") { $0.showDemo(.init(text: "4 of 5 windows placed"), step: .windows) }
            scenes("deleted") { $0.showDemo(.init(text: "Recording is deleted"), step: .deleted(WindowScene.demo[1], at: 1), list: [WindowScene.demo[0], WindowScene.demo[2]]) }
            scenes("empty") { $0.showDemo(nil, list: []) }
            scenes("naming") { $0.startNaming() }
            scenes("nothing") { $0.startNaming(); $0.showDemo(.init(text: "No window to save", isProblem: true)) }
            scenes("long") { $0.showDemo(.init(text: "12 of 14 windows placed"), step: .windows, list: WindowScene.demo(names: ["Schreibtisch im Arbeitszimmer", "Bildschirmaufnahme für die Veröffentlichung", "Unterwegs", "Betriebsversammlung", "Steuererklärung"])) }
            for look in Look.allCases { desk("scenes-look-\(look.rawValue)", .windows) { $0.preferences.values.appearanceOptions = look.options; $0.windows.scenes.showDemo(.init(text: "5 windows placed"), step: .windows) } }
            for (name, state) in [("first", SpeedTest.DemoState.first), ("running", .running), ("failed", .failed), ("done", .done)] {
                desk("speed-\(name)", .system) { $0.system.speed.isShown = true; $0.system.speed.loadDemo(state) }
            }
            for (name, state) in [("away", DevicesModel.DemoState.away), ("connecting", .connecting), ("failed", .failed)] { desk("devices-\(name)", .devices) { $0.devices.showDemo(state) } }
            desk("devices-now", .devices) { _ in }
            for (name, count, charger) in [("charging", 4, ChargerDetails(watts: 68, fullAt: Date(timeIntervalSince1970: 1_791_996_600))), ("charging-early", 4, ChargerDetails(watts: 68)), ("charging-two", 2, ChargerDetails()), ("charging-none", 0, ChargerDetails(watts: 140))] {
                desk("devices-\(name)", .devices) {
                    $0.hardware.showDemo(charger)
                    $0.preferences.values.devicesOptions.hidden = Set($0.devices.devices.dropFirst(count).map(\.id))
                    if count == 0 { $0.devices.showDemo(.none) }
                }
            }
            for (name, title, repeats, isUsed) in [("new", "Dinner with Sofia", false, true), ("long", "Betriebsversammlung der Abteilungsleitungen im großen Saal", true, false), ("known", "Lisbon", false, true)] {
                desk("countdown-event-\(name)", .countdown) {
                    if isUsed { $0.preferences.values.pages.append(Page(left: .countdown)) } else if !isHalf { $0.preferences.values.pages = [Page(left: .timer)] }
                    $0.countdown.add(CountdownWish(title: title, day: $0.countdown.today.adding(12), isRepeating: repeats))
                }
            }
            for (name, state) in [("rows", DevicesModel.DemoState.connecting), ("failed", .failed)] {
                desk("devices-long-\(name)", .devices) {
                    let names = ["Kopfhörer von Annegret Schwarzenberger", "Schreibtischmaus im Arbeitszimmer", "Bildschirmtastatur für unterwegs", "Küchenlautsprecher mit Unterhaltungselektronik"]
                    for (device, name) in zip($0.devices.devices, names) { $0.preferences.values.devicesOptions.names[device.id] = name }
                    $0.devices.showDemo(state)
                }
            }
            desk("tools-new", .tools) { $0.preferences.values.toolsOptions.tools = [.keyboard, .microphone, .awake] }
            desk("tools-keyboard-row", .tools) { $0.preferences.values.toolsOptions.tools = [.keyboard, .microphone, .output, .awake, .color, .disks] }
            desk("tools-locked", .tools) { $0.tools.keyboard.showDemo(secondsLeft: 45) }
            desk("tools-lock-access", .tools) { $0.tools.keyboard.showDemo(trouble: .needsAccess) }
            desk("tools-lock-password", .tools) { $0.tools.keyboard.showDemo(trouble: .passwordField) }
            desk("speed-button", .system) { $0.system.resource = .network }
            for look in Look.allCases { desk("tools-shortcuts-\(look.rawValue)", .tools) { $0.preferences.values.appearanceOptions = look.options; showShortcuts($0, [.running, .answered]) } }
            desk("tools-shortcuts-rows", .tools) { showShortcuts($0, [.running, .answered, .failed, .gone]) }
            desk("tools-shortcuts-long", .tools) { showShortcuts($0, [.running, .gone, .failed, .answered], names: ["Bildschirmfotos für die Veröffentlichung verkleinern", "Wochenbericht an die Abteilungsleitung schicken", "Zeiterfassung im Außendienst beginnen", "Rechnungen"]) }
        }
        renderScript(to: folder)
        for shape in [MirrorOptions.Shape.tile, .whole, .circle] {
            for size in [ActivitySize.half, .full] {
                for hasLight in [false, true] {
                    // A drawn face in the middle of a call's picture, because no camera may run here.
                    let model = MirrorModel(), width = size == .half ? Theme.halfWidth : Theme.fullWidth
                    let options = MirrorOptions(shape: shape, hasLight: hasLight)
                    model.preferences.values.mirrorOptions = options
                    let view = Tile(padding: 0) { MirrorFrame(options: options, showsControls: true) { MirrorSample() } controls: { MirrorControls(model: model, size: size) } }
                    write(view.frame(width: width, height: Theme.contentHeight).padding(Theme.margin).foregroundStyle(Theme.primary).background(Theme.ink).environment(\.colorScheme, .dark),
                          size: CGSize(width: width + Theme.margin * 2, height: Theme.contentHeight + Theme.margin * 2),
                          to: folder.appending(path: "mirror-\(shape.rawValue)-\(size == .half ? "half" : "full")\(hasLight ? "-light" : "").png"))
                }
            }
        }
        let mouse = DeviceAlert(reason: .low, name: "Desk mouse", symbol: "computermouse.fill", battery: 18, timeLeft: "About 5h left")
        island("hud-device", height: 60) { $0.hud.show(mouse.event, for: 60) }
        for isHalf in [true, false] {
            func scene(_ name: String, _ activity: ActivityID, _ show: @escaping (Services) -> Void) {
                island("\(name)\(isHalf ? "-half" : "")") { services in
                    services.preferences.values.pages = [Page(left: activity, right: isHalf ? .notes : nil)]
                    (services.state.phase, services.state.pageIndex) = (.open, 0)
                    show(services)
                }
            }
            scene("timer-idle", .timer) { $0.timer.cancelTimer() }
            scene("timer-focus-idle", .timer) { $0.timer.cancelTimer(); $0.timer.isFocusing = true; $0.preferences.values.timerOptions.presets = [FocusPreset(name: "Deep work", focus: 50, rest: 10), FocusPreset(name: "Short", focus: 15, rest: 3)] }
            scene("timer-focus", .timer) { $0.timer.showDemoRound(.focus(minutes: 25)) }
            for (name, letters) in [("", "Quarterly report"), ("-long", "Steuererklärung für Donaudampfschifffahrtsgesellschaft vorbereiten")] {
                scene("timer-named\(name)", .timer) { $0.timer.showDemoRound(.focus(minutes: 25), on: letters) }
                scene("timer-named-hours\(name)", .timer) { $0.timer.showDemoRound(.focus(minutes: 90), on: letters, secondsLeft: 3899) }
                scene("timer-named-over\(name)", .timer) { $0.timer.showDemoEnd(of: .focus(minutes: 25), on: letters) }
                scene("timer-named-unwritten\(name)", .timer) { $0.timer.showDemoEnd(of: .focus(minutes: 25), on: letters); $0.timer.keeper.failure = .refused }
                scene("timer-named-idle\(name)", .timer) { $0.timer.cancelTimer(); ($0.timer.isFocusing, $0.timer.name) = (true, letters) }
                scene("timer-naming\(name)", .timer) { $0.timer.cancelTimer(); ($0.timer.isFocusing, $0.timer.isNaming, $0.timer.name) = (true, true, name.isEmpty ? "" : letters) }
            }
            scene("timer-named-next", .timer) { $0.timer.showDemoEnd(of: .rest(minutes: 5), on: "Quarterly report") }
            scene("timer-break-unwritten", .timer) { $0.timer.showDemoRound(.rest(minutes: 5)); $0.timer.keeper.failure = .noAccess }
            scene("timer-named-mono", .timer) { $0.preferences.values.appearanceOptions = Look.mono.options; $0.timer.cancelTimer(); ($0.timer.isFocusing, $0.timer.name) = (true, "Quarterly report") }
            scene("timer-break", .timer) { $0.timer.showDemoRound(.rest(minutes: 5)) }
            scene("timer-over", .timer) { $0.timer.showDemoEnd(of: nil) }
            scene("timer-break-over", .timer) { $0.timer.showDemoEnd(of: .rest(minutes: 5)) }
            for (name, names) in [("", ["Pasta", nil, "Laundry"]), ("-long", ["Kartoffelgratin mit Rosmarin", "Wäschetrockner im Keller", "Donaudampfschifffahrt"])] as [(String, [String?])] {
                let others = [(names[0], 10, 245.0), (names[1], 90, 3899), (names[2], 45, 0)]
                scene("timers\(name)", .timer) { $0.timer.showDemoOthers(others) }
                scene("timers-round\(name)", .timer) { $0.timer.showDemoRound(.focus(minutes: 25), on: "Quarterly report"); $0.timer.showDemoOthers(others + [(nil, 5, 100)]) }
                scene("timers-side\(name)", .timer) { $0.timer.showDemoOthers(others, shows: 0) }
                scene("timers-over\(name)", .timer) { $0.timer.showDemoOthers(others, shows: 2) }
                scene("timers-naming\(name)", .timer) { $0.timer.showDemoOthers(others, shows: 0); $0.timer.startNaming() }
            }
            scene("timers-two", .timer) { $0.timer.showDemoOthers([("Pasta", 10, 245)]) }
            scene("timers-adding", .timer) { $0.timer.showDemoOthers([("Pasta", 10, 245)]); $0.timer.add() }
            scene("timers-adding-round", .timer) { $0.timer.showDemoRound(.focus(minutes: 25)); $0.timer.add() }
            scene("timers-mono", .timer) { $0.preferences.values.appearanceOptions = Look.mono.options; $0.timer.showDemoOthers([("Pasta", 10, 245), (nil, 45, 0)]) }
            scene("clocks-unmarked", .clocks) { $0.clocks.clearTimes() }
            scene("clocks-suggested", .clocks) { $0.clocks.clearTimes(); $0.clocks.suggest(around: []) }
        }
        renderNotes(to: folder)
        island("tasks-note") { services in
            services.state.phase = .open
            services.state.solo = .tasks
            services.tasks.items.first { $0.note != nil }.map(services.tasks.toggleNote)
        }
        for size in [ActivitySize.half, .full] {
            island("tasks-ahead\(size == .half ? "-half" : "")") { services in
                services.state.phase = .open
                if size == .full { services.state.solo = .tasks } else { services.preferences.values.pages = [Page(left: .tasks, right: .notes)] }
                services.tasks.lookAhead(true)
            }
        }
        // Every component in each finished look, with the closed island and the page above.
        for look in Look.allCases {
            let services = demoServices()
            services.preferences.values.appearanceOptions = look.options
            (services.state.phase, services.state.openDisplay) = (.open, 2)
            write(LookSheet(services: services), size: LookSheet.size, to: folder.appending(path: "look-\(look.rawValue).png"))
        }
        func window(_ name: String, _ activity: ActivityID, isPinned: Bool = false, isTall: Bool = false, look: Look? = look) {
            let window = StandaloneWindow(activity: activity, isPinned: isPinned), size = StandaloneView.size(isTall: isTall)
            window.state.tall = isTall ? .clipboard : nil
            let services = demoServices()
            if let look { services.preferences.values.appearanceOptions = look.options }
            write(StandaloneView(window: window, services: services).frame(width: size.width, height: size.height).padding(30).background { Wallpaper() },
                  size: CGSize(width: size.width + 60, height: size.height + 60), to: folder.appending(path: "window-\(name).png"))
        }
        for activity in ActivityID.allCases { window(activity.rawValue, activity, isPinned: activity.startsPinned) }
        window("clipboard-history", .clipboard, isTall: true)
        for query in ["bring back", "scene"] {
            island("scenes-search-\(query.prefix(5))", height: 440) { services in
                (services.state.phase, services.state.tall) = (.open, .quick)
                services.windows.scenes.showDemo(nil, step: .windows)
                services.quick.query = query
            }
        }
        for (name, scene, notice) in [("", String?.some("Work"), ScenesModel.Notice(text: "4 of 5 windows placed")), ("-none", "Betriebsvers…", .init(text: "No window placed", isProblem: true)), ("-undo", nil, .init(text: "5 windows put back"))] {
            island("hud-scene\(name)", height: 60) { $0.hud.show(notice.event(scene), for: 60) }
        }
        for look in Look.allCases {
            for activity in [ActivityID.clocks, .timer] { window("\(activity.rawValue)-\(look.rawValue)", activity, look: look) }
            window("clipboard-\(look.rawValue)", .clipboard, isTall: true, look: look)
            island("quick-look-\(look.rawValue)", height: 440) { services in
                services.preferences.values.appearanceOptions = look.options
                (services.state.phase, services.state.tall) = (.open, .quick)
                services.quick.query = "clock"
            }
        }
        for (name, text) in [("date", "Lunch with Sam at Harbour Cafe, Thursday 1pm"), ("address", "1 Infinite Loop, Cupertino, CA 95014")] {
            for look in Look.allCases {
                island("quick-copied-\(name)-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .quick)
                    services.quick.offerDemo(text)
                }
            }
        }
        for look in Look.allCases {
            for (name, step) in [("blanks", 0), ("choices", 1)] {
                island("quick-\(name)-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .quick)
                    services.quick.save(Snippet(name: "Reply to a customer", text: #"Hi {argument name="Name"},\n\nthanks for writing about {argument name="Topic" default="your order"}. I will be back to you by {date offset="+2d"}.\n\n{argument name="Ending" options="Best, Thanks, Speak soon"},\nSam"#.replacing("\\n", with: "\n")))
                    services.quick.query = "reply"
                    let paster = Paster(preferences: services.preferences) {}
                    services.quick.selected.map { services.quick.run($0, paster: paster) }
                    services.quick.typed = "Maya"
                    if step == 1 { (1...2).forEach { _ in services.quick.fill(paster: paster) } }
                }
            }
        }
        for look in Look.allCases {
            for isRunning in [false, true] {
                island("quick-shortcut\(isRunning ? "-running" : "")-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .quick)
                    if isRunning { services.tools.shortcuts.showDemo(.running) }
                    services.quick.query = "resize"
                }
            }
        }
        for (name, result) in [("done", AppleShortcuts.Result(text: "Done", works: true)), ("answer", .init(text: "Battery at 84%, about 5 hours 20 minutes", works: true)), ("failed", .init(text: "Could not finish", works: false))] {
            island("hud-shortcut-\(name)", height: 60) { $0.hud.show(HUDEvent(AppleShortcut(id: "", name: name == "done" ? "Start work" : "Bildschirmfotos für die Veröffentlichung verkleinern"), result), for: 60) }
        }
        for look in Look.allCases {
            for (name, printed) in [("script", nil), ("output", "Branch   Ahead  Behind\nmain     0      0\nsearch   7      2\nnotes    1      0\n\n3 branches, 1 to merge")] as [(String, String?)] {
                island("quick-\(name)-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .quick)
                    let header = "# @raycast.schemaVersion 1\n# @raycast.title Branch report\n# @raycast.mode fullOutput\n# @raycast.icon 🌿\n# @raycast.packageName Git\n# @raycast.description Which branches are ahead of the server."
                    SearchScript(path: "/Scripts/branches.sh", text: header).map { services.quick.showDemo($0, printing: printed) }
                }
            }
            island("quick-define-\(look.rawValue)", height: 440) { services in
                services.preferences.values.appearanceOptions = look.options
                (services.state.phase, services.state.tall) = (.open, .quick)
                services.quick.query = "define serendipity"
                RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            }
            for name in ["actions", "keyword", "record", "close"] {
                island("quick-\(name)-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .quick)
                    let quick = services.quick
                    services.preferences.values.searchHandles = [QuickHandle(id: "app:/System/Applications/Mail.app", name: "Mail", keyword: "m", shortcut: HotKey(keyCode: 46, modifiers: [.control, .option]))]
                    quick.query = name == "close" ? "calendra" : "mail"
                    guard name != "close", let mail = quick.selected else { return }
                    quick.toggleActions()
                    if name == "keyword" { quick.askForKeyword(mail) }
                    if name == "record", let action = mail.shortcutAction { quick.pane = .recording(mail, action) }
                }
            }
        }
        island("quick-component", height: 440) { $0.state.phase = .open; $0.state.tall = .quick; $0.quick.query = "clock" }
        for (name, query) in [("event", "design"), ("fallback", "xqzt call the printer"), ("setup", "use w"), ("focus", "focus")] {
            island("quick-\(name)", height: 440) { services in
                services.preferences.values.addSetup(named: "Work")
                services.preferences.values.addSetup(named: "Travel")
                (services.state.phase, services.state.tall) = (.open, .quick)
                services.quick.query = query
            }
        }
        for (name, query) in [("volume", "volume"), ("output", "sound output"), ("eject", "eject"), ("add-event", "event Lunch with Sam 1pm"), ("file", "budget"), ("picture", "signups"), ("note", "lemons"), ("today", "daily note")] {
            island("quick-\(name)", height: 440) { services in
                (services.state.phase, services.state.tall) = (.open, .quick)
                services.quick.query = query
            }
        }
        for look in Look.allCases {
            for (name, query) in [("translate", "translate Thanks for the quick reply, see you tomorrow! to german"), ("translate-long", "translate Thank you for getting back to us so quickly about the privacy rules. We will talk about the speed limit tomorrow afternoon. to german"), ("translate-missing", "translate good morning to japanese"), ("rates", "2,500 usd in rupees"),
                                  ("port", "port 3000"), ("password", "password 20"), ("qr", "qr https://example.com/menu")] {
                island("quick-\(name)-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .quick)
                    services.quick.query = query
                    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
                }
            }
            for (name, rows) in ClipboardDemo.tables {
                island("clipboard-table-\(name)-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .clipboard)
                    let clipboard = services.clipboard, answer = name == "none" ? .nothing : PictureTable(rows).map(TableReader.Answer.found)
                    Task {
                        clipboard.keep(ClipboardDemo.pictureOfATable)
                        clipboard.finder.filter = .images
                        clipboard.perform(.forms, with: Paster(preferences: services.preferences) {})
                        clipboard.finder.actionIndex = clipboard.forms.firstIndex { $0.title == "Table" } ?? 0
                        clipboard.table = answer.map { (ClipboardDemo.pictureOfATable.item.id, $0) }
                    }
                }
            }
            for (name, outcome) in [("done", CopyWriter.Outcome?.some(.done(ClipboardDemo.shorter))), ("writing", nil), ("language", .language), ("unavailable", .unavailable)] {
                island("clipboard-rewritten-\(name)-\(look.rawValue)", height: 440) { services in
                    services.preferences.values.appearanceOptions = look.options
                    (services.state.phase, services.state.tall) = (.open, .clipboard)
                    let clipboard = services.clipboard, paster = Paster(preferences: services.preferences) {}
                    Task {
                        clipboard.finder.filter = .text
                        clipboard.perform(.move(1), with: paster)
                        clipboard.perform(.forms, with: paster)
                        clipboard.finder.actionIndex = clipboard.forms.firstIndex { $0.title == Rewording.shorter.title } ?? 0
                        if let outcome, let item = clipboard.finder.subject { clipboard.reworded = (item.id, [.shorter: outcome]) }
                    }
                }
            }
            island("clipboard-translated-\(look.rawValue)", height: 440) { services in
                services.preferences.values.appearanceOptions = look.options
                (services.state.phase, services.state.tall) = (.open, .clipboard)
                let paster = Paster(preferences: services.preferences) {}
                Task {
                    services.clipboard.finder.filter = .text
                    [.forms, .move(20)].forEach { services.clipboard.perform($0, with: paster) }
                    await services.clipboard.translateShown()
                }
            }
        }
        island("quick-quit", height: 440) { services in
            (services.state.phase, services.state.tall) = (.open, .quick)
            services.quick.query = "quit"
            services.quick.selected.map { services.quick.run($0, paster: Paster(preferences: services.preferences) {}) }
        }
        island("hud-mic", height: 60) { $0.hud.show(HUDEvent(kind: .limit, symbol: "mic.slash.fill", tint: Theme.red, level: nil, text: "Mic muted"), for: 60) }
        island("quick-private", height: 440) { $0.state.phase = .open; $0.state.tall = .quick; $0.quick.options.showsRecent = false }
        island("quick-snippet", height: 440) { services in
            services.state.phase = .open
            services.state.tall = .quick
            services.quick.save(Snippet(name: "Long one", text: (1...40).map { "Line \($0) of a long text" }.joined(separator: "\n")))
            services.quick.query = "long one"
        }
        renderDownloads(to: folder)
        island("shelf-drop") { $0.state.phase = .open; $0.state.solo = .shelf; $0.state.isDropTarget = true }
        for (index, step) in WelcomeStep.allCases.enumerated() {
            write(WelcomePreview(step: step), size: WelcomeView.size, to: folder.appending(path: "welcome-\(index + 1).png"))
        }
        write(WelcomePreview(step: .choose, choosing: [.focus, .zones], city: ClockPlace(zone: "Asia/Kolkata", city: "Bengaluru")),
              size: WelcomeView.size, to: folder.appending(path: "welcome-city.png"))
        write(WelcomeCityPicker(clocks: demoServices().clocks) { _ in }.background(Color(nsColor: .windowBackgroundColor)), size: CGSize(width: 300, height: 180), to: folder.appending(path: "welcome-city-picker.png"))
        for isOneSided in [false, true] {
            let side = isOneSided ? "-left" : ""
            island("closed-join\(side)", height: 60) {
                ($0.preferences.values.compactOrder, $0.preferences.values.keepsRightSideFree) = ([.calendar], isOneSided)
                $0.calendar.showDemoCall(minutesLate: 4)
            }
            for look in Look.allCases {
                island("closed-mirror\(side)-\(look.rawValue)", height: 60) {
                    ($0.preferences.values.compactOrder, $0.preferences.values.keepsRightSideFree) = ([.calendar], isOneSided)
                    $0.preferences.values.appearanceOptions = look.options
                    $0.calendar.showDemoCall(minutesLate: -2)
                }
            }
            island("closed-keyboard\(side)", height: 60) {
                $0.preferences.values.keepsRightSideFree = isOneSided
                $0.tools.keyboard.showDemo(secondsLeft: 45)
            }
            for isCall in [true, false] {
                let services = demoServices(), place = IslandPlace(display: 1, metrics: services.state.metrics)
                (place.showsOnlyAlerts, services.preferences.values.keepsRightSideFree) = (true, isOneSided)
                if isCall { services.calendar.showDemoCall(minutesLate: 0) } else { services.timer.showDemoEnd(of: .focus(minutes: 25)) }
                write(NotchRootView(services: services, place: place).frame(width: 760, height: 60).background { Color.gray },
                      size: CGSize(width: 760, height: 60), to: folder.appending(path: "closed-fullscreen-\(isCall ? "call" : "timer")\(side).png"))
            }
            for look in Look.allCases {
                let services = demoServices(), place = IslandPlace(display: 1, metrics: services.state.metrics)
                (place.showsOnlyAlerts, services.preferences.values.keepsRightSideFree, services.preferences.values.appearanceOptions) = (true, isOneSided, look.options)
                services.calendar.showDemoMeeting(place: "Studio 2")
                write(NotchRootView(services: services, place: place).frame(width: 760, height: 60).background { Color.gray },
                      size: CGSize(width: 760, height: 60), to: folder.appending(path: "closed-fullscreen-meeting\(side)-\(look.rawValue).png"))
            }
            island("closed-place\(side)", height: 60) {
                ($0.preferences.values.compactOrder, $0.preferences.values.keepsRightSideFree) = ([.calendar], isOneSided)
                $0.preferences.values.calendarOptions.closedText = .place
            }
            for session in [FocusSession.focus(minutes: 25), .rest(minutes: 5)] {
                island("closed-\(session.isFocus ? "break" : "focus")\(side)", height: 60) {
                    ($0.preferences.values.compactOrder, $0.preferences.values.keepsRightSideFree) = ([.timer], isOneSided)
                    $0.timer.showDemoEnd(of: session)
                }
            }
        }
        for isOver in [true, false] {
            island("closed-named-\(isOver ? "over" : "round")", height: 60) {
                ($0.preferences.values.compactOrder, $0.preferences.values.timerOptions.closedText) = ([.timer], .nameAndTime)
                if isOver { $0.timer.showDemoEnd(of: .focus(minutes: 25), on: "Quarterly report") } else { $0.timer.showDemoRound(.focus(minutes: 25), on: "Quarterly report") }
            }
        }
        island("closed-timers", height: 60) { $0.preferences.values.compactOrder = [.timer]; $0.timer.showDemoOthers([("Pasta", 10, 245)]) }
        for (name, query, count) in [("add", "timer 10 pasta", 2), ("full", "timer 10", 4), ("stop", "stop timer", 3)] {
            island("quick-timers-\(name)", height: 440) { services in
                (services.state.phase, services.state.tall) = (.open, .quick)
                services.timer.showDemoOthers(Array([("Pasta", 10, 245.0), (nil, 90, 3899), ("Laundry", 45, 2000)].prefix(count - 1)))
                services.quick.timers = { [timer = services.timer] in QuickTimers(listed: timer.listed, hasRoom: timer.hasRoom) }
                services.quick.query = query
            }
        }
        renderRoundCalendar(to: folder)
        renderMeetingAlert(to: folder)
        renderShortcuts(to: folder)
        renderGeneral(to: folder)
        renderLibrary(to: folder)
        renderShortcutSettings(to: folder)
        renderConnections(to: folder)
        renderSetups(to: folder)
        let search = demoServices()
        search.preferences.values.searchHandles = [QuickHandle(id: "app:/System/Applications/Mail.app", name: "Mail", keyword: "m", shortcut: HotKey(keyCode: 46, modifiers: [.control, .option]))]
        search.quick.options.scriptFolders = ["/Users/sam/Scripts"]
        write(Form { QuickSettings(model: search.quick) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
              size: CGSize(width: 540, height: 2100), to: folder.appending(path: "settings-search-whole.png"))
        let agents = demoServices()
        agents.agents.showDemoAccounts(["Private", "Work"])
        write(Form { AgentsSettings(model: agents.agents) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
              size: CGSize(width: 540, height: 1560), to: folder.appending(path: "settings-agents-whole.png"))
        let following = demoServices()
        following.preferences.values.agentsOptions.followsSessions = true
        write(Form { AgentLiveSettings(model: following.agents) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
              size: CGSize(width: 540, height: 900), to: folder.appending(path: "settings-agents-following.png"))
        for (name, isAllowed) in [("", true), ("-locked", false)] {
            let model = demoServices().windows
            model.scenes.showDemo(.init(text: "4 of 5 windows placed"), step: .windows, list: isAllowed ? WindowScene.demo(names: ["Work", "Bildschirmaufnahme für die Veröffentlichung", "Travel"]) : [], isAllowed: isAllowed)
            if !isAllowed { model.scenes.leave() }
            write(Form { ScenesSettings(model: model) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 540, height: 420), to: folder.appending(path: "scenes-settings\(name).png"))
        }
        let capture = demoServices()
        capture.preferences.values.captureOptions.destination = .folder
        write(Form { CaptureSettings(model: capture.capture, preferences: capture.preferences) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
              size: CGSize(width: 540, height: 1300), to: folder.appending(path: "settings-capture-whole.png"))
        let clipboard = demoServices()
        clipboard.clipboard.keptPictures = 12
        write(Form { ClipboardSettings(model: clipboard.clipboard, preferences: clipboard.preferences) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
              size: CGSize(width: 540, height: 1100), to: folder.appending(path: "settings-clipboard-whole.png"))
        for (name, state) in [("off", CopyWriter.State.off), ("preparing", .preparing), ("impossible", .impossible)] {
            let services = demoServices()
            services.clipboard.writer?.state = { state }
            services.clipboard.writerState = state
            write(Form { ClipboardSettings(model: services.clipboard, preferences: services.preferences) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 540, height: 340), to: folder.appending(path: "settings-clipboard-model-\(name).png"))
        }
        let drafts = QuickModel(preferences: search.preferences, folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        drafts.snippetDrafts?.keep(Snippet(name: "Email sign-off", text: "Best wishes, Sam"), isNew: true)
        write(SnippetEditor(model: drafts, snippet: Snippet(), isNew: true).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
              size: CGSize(width: 440, height: 480), to: folder.appending(path: "settings-snippet-draft.png"))
        renderFeedback(to: folder)
        for section in SettingsSection.main + ActivityID.allCases.map(SettingsSection.component) {
            let services = demoServices()
            let navigation = SettingsNavigation()
            navigation.section = section
            write(SettingsView(services: services, navigation: navigation).frame(width: 760, height: 560).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 760, height: 560), to: folder.appending(path: "settings-\(section.title.lowercased().replacing(" ", with: "-")).png"))
        }
    }

    private static func renderDownloads(to folder: URL) {
        func scene(_ name: String, isClosed: Bool = false, half: Bool = false, look: Look? = nil, _ show: (Services) -> Void) {
            let services = demoServices(), size = CGSize(width: 760, height: isClosed ? 60 : 240)
            services.preferences.values.pages = [Page(left: .shelf, right: half ? .timer : nil)]
            if let look { services.preferences.values.appearanceOptions = look.options }
            (services.state.phase, services.state.pageIndex) = (isClosed ? .closed : .open, 0)
            show(services)
            write(NotchRootView(services: services).frame(width: size.width, height: size.height).background(alignment: .top) { Desktop() }, size: size, to: folder.appending(path: "downloads-\(name).png"))
        }
        let all = ShelfDemo.downloads
        for look in Look.allCases {
            scene("closed-\(look.rawValue)", isClosed: true, look: look) { $0.shelf.downloads.loadDemo([all[0]]) }
            scene("open-\(look.rawValue)", look: look) { $0.shelf.downloads.loadDemo(all) }
        }
        scene("closed-size", isClosed: true) { $0.shelf.downloads.loadDemo([all[2]]) }
        scene("closed-full", isClosed: true) { $0.shelf.downloads.loadDemo([all[1]]) }
        scene("closed-done", isClosed: true) { $0.shelf.downloads.loadDemo(justDone: all[0].name) }
        scene("closed-left", isClosed: true) { $0.preferences.values.keepsRightSideFree = true; $0.shelf.downloads.loadDemo([all[0]]) }
        for half in [true, false] {
            let side = half ? "-half" : ""
            if half { scene("open-half", half: true) { $0.shelf.downloads.loadDemo(all) } }
            scene("first\(side)", half: half) { $0.shelf.loadEmptyDemo(); $0.shelf.downloads.loadDemo([all[0]]) }
            scene("refused\(side)", half: half) { $0.shelf.downloads.loadDemo(isRefused: true) }
            scene("refused-empty\(side)", half: half) { $0.shelf.loadEmptyDemo(); $0.shelf.downloads.loadDemo(isRefused: true) }
        }
        let film = ShelfDemo.smaller[0], report = ShelfSmallerQueue.Job(source: URL(filePath: "/Sample/Invoice 204.pdf"), purpose: .keep, isRunning: true)
        let done = ShelfSmallerQueue.Outcome(made: ["Geburtstagsfeier Großmutter 2026 small.mp4"], before: 1_240_000_000, after: 184_300_000)
        let left = ShelfSmallerQueue.Outcome(left: [.init(name: film.name, trouble: .notSmaller)]), several = ShelfSmallerQueue.Outcome(made: ["a", "b"], left: [.init(name: film.name, trouble: .protected)])
        let failed = ShelfSmallerQueue.Outcome(left: [.init(name: film.name, trouble: .diskFull)])
        for look in Look.allCases {
            scene("smaller-closed-\(look.rawValue)", isClosed: true, look: look) { $0.shelf.smaller.loadDemo([film]) }
            scene("smaller-open-\(look.rawValue)", look: look) { $0.shelf.smaller.loadDemo(ShelfDemo.smaller); $0.shelf.downloads.loadDemo([all[0]]) }
        }
        scene("smaller-closed-pdf", isClosed: true) { $0.shelf.smaller.loadDemo([report]) }
        for (name, outcome) in [("done", done), ("left", left), ("several", several), ("failed", failed)] {
            scene("smaller-closed-\(name)", isClosed: true) { $0.shelf.smaller.loadDemo(justDone: outcome) }
            for half in [true, false] { scene("smaller-\(name)\(half ? "-half" : "")", half: half) { $0.shelf.loadDemo(outcome) } }
        }
        scene("smaller-open-half", half: true) { $0.shelf.smaller.loadDemo([report]); $0.shelf.loadEmptyDemo() }
        let services = demoServices()
        services.preferences.values.shelfOptions.showsDownloads = true
        services.shelf.downloads.loadDemo(isRefused: true)
        write(Form { services.options(for: .shelf) }.formStyle(.grouped).frame(width: 540, height: 900).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
              size: CGSize(width: 540, height: 900), to: folder.appending(path: "downloads-settings.png"))
    }

    /// The cards, what a search finds, one up close, and the row of colours, in every look and also on a light Mac.
    private static func renderConnections(to folder: URL) {
        // Any program that is there. Nothing here runs it.
        let cli = GitHubCLI(places: [URL(filePath: "/usr/bin/true")])
        func row(_ name: String, _ service: ConnectorID, failure: String? = nil) {
            let connections = Connections(store: MemorySecretStore(), defaults: nil, cli: cli)
            for isDark in [true, false] {
                write(Form { ConnectorRow(connector: service, connections: connections, isEditing: true, failure: failure) }.formStyle(.grouped)
                    .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, isDark ? .dark : .light),
                      size: CGSize(width: 560, height: 300), to: folder.appending(path: "connect-\(name)\(isDark ? "" : "-light").png"), isDark: isDark)
            }
        }
        for isHalf in [true, false] {
            let services = demoServices()
            services.tasks.showDemoTickTick()
            services.preferences.values.pages = [Page(left: .tasks, right: isHalf ? .timer : nil)]
            services.state.phase = .open
            write(NotchRootView(services: services).frame(width: 760, height: 240).background(alignment: .top) { Desktop() },
                  size: CGSize(width: 760, height: 240), to: folder.appending(path: "tasks-ticktick\(isHalf ? "-half" : "").png"))
        }
        row("github", .github)
        row("ticktick", .ticktick)
        row("github-failed", .github, failure: GitHubCLI.Failure.noLogin.text)
        for isHalf in [true, false] {
            for (name, failure) in [("cli", PullFailure.cli(.noLogin)), ("cli-old", .cli(.tooOld))] {
                let services = demoServices()
                services.pulls.showDemo(failure)
                services.preferences.values.pages = [Page(left: .pulls, right: isHalf ? .timer : nil)]
                services.state.phase = .open
                write(NotchRootView(services: services).frame(width: 760, height: 240).background(alignment: .top) { Desktop() },
                      size: CGSize(width: 760, height: 240), to: folder.appending(path: "pulls-\(name)\(isHalf ? "-half" : "").png"))
            }
        }
    }

    private static func renderLibrary(to folder: URL) {
        func scene(_ name: String, size: CGSize, isDark: Bool = true, @ViewBuilder _ content: () -> some View) {
            let view = content().frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor))
            write(view.environment(\.colorScheme, isDark ? .dark : .light), size: size, to: folder.appending(path: "library-\(name).png"), isDark: isDark)
        }
        func library(_ query: String = "", shown: ActivityID? = nil, look: Look = .original) -> LibraryView {
            let services = demoServices()
            services.preferences.values.appearanceOptions = look.options
            return LibraryView(preferences: services.preferences, navigation: SettingsNavigation(), tryOut: { _ in }, query: query, shown: shown)
        }
        scene("all", size: CGSize(width: 550, height: 3900)) { library() }
        scene("light", size: CGSize(width: 550, height: 1200), isDark: false) { library() }
        scene("narrow", size: CGSize(width: 430, height: 900)) { library() }
        scene("wide", size: CGSize(width: 900, height: 900)) { library() }
        scene("accent", size: CGSize(width: 550, height: 1200)) { library(look: .accent) }
        scene("found", size: CGSize(width: 550, height: 700)) { library("color picker") }
        scene("nothing", size: CGSize(width: 550, height: 420)) { library("music") }
        for activity in [ActivityID.calendar, .mirror, .system] { scene("detail-\(activity.rawValue)", size: CGSize(width: 550, height: 980)) { library(shown: activity) } }
        for isDark in [true, false] {
            scene("colours\(isDark ? "" : "-light")", size: CGSize(width: 500, height: 250), isDark: isDark) {
                Form {
                    ForEach([nil, .hue(.green), .custom(0x3A7BD5)] as [Pigment?], id: \.self) { PigmentPicker(selection: .constant($0), first: .hue(.orange), firstTitle: "The usual one") }
                }
                .formStyle(.grouped)
            }
            scene("exact\(isDark ? "" : "-light")", size: CGSize(width: 380, height: 60), isDark: isDark) { ExactColour(pigment: .hue(.orange), choose: { _ in }) {} }
        }
    }

    /// The whole page, with everything fine and with every kind of thing to do.
    private static func renderGeneral(to folder: URL) {
        for needs in [false, true] {
            let services = demoServices()
            var access: WelcomeAccess?
            if needs {
                (services.preferences.values.pinned, services.quick.unavailableShortcuts) = ([.tasks, .windows], [.quick, .clipboard])
                access = .sample([.calendar: .denied, .accessibility: .denied, .reminders: .granted])
            }
            let height: CGFloat = needs ? 1560 : 1300
            write(Form { GeneralSettings(services: services, navigation: SettingsNavigation(), access: access) }.formStyle(.grouped).frame(width: 540, height: height)
                .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark), size: CGSize(width: 540, height: height), to: folder.appending(path: "general-\(needs ? "needs-you" : "fine").png"))
        }
    }

    /// In a folder somebody chose: ready, and everything that can be wrong with it.
    private static func renderNotes(to folder: URL) {
        let long = ["Besprechung zur Barrierefreiheitsstärkungsgesetzgebung, Donnerstag, 31. Dezember 2026", "2026-12-31", "Groceries", "📚 Books"].enumerated().map { Note(id: $0 + 10, name: $1) }
        let text = "---\ntags: [work]\n---\n- [x] Agenda verschicken\n- [ ] Raum für die Besprechung buchen"
        func opened(_ state: Note.LoadState) -> [Note] { [Note(id: 1, name: "Design review", text: state == .loaded ? text : "", saved: text, state: state)] + long }
        let scenes: [(String, @MainActor (NotesModel) -> Void)] = [
            ("folder", { $0.showDemo((0..<130).reduce(into: opened(.loaded)) { $0.append(Note(id: 100 + $1, name: "Note \($1)")) }) }),
            ("both", { $0.showDemo(opened(.loaded), keptBoth: true) }),
            ("today", { $0.showDemo([Note(id: 9, name: "Daily/2026-12-31", state: .loaded)] + long.filter { $0.name != "2026-12-31" }) }),
            ("cloud", { $0.showDemo(opened(.inCloud)) }),
            ("refused", { $0.showDemo(opened(.refused("It is too large for a note. Another app can open it."))) }),
            ("gone", { $0.showDemo([Note(id: 1)], failure: "The folder “Vault” does not exist.") }),
        ]
        for (name, show) in scenes {
            for look in [Look.original, .mono] {
                for size in [ActivitySize.half, .full] {
                    let services = demoServices(), width = size == .half ? Theme.halfWidth : Theme.fullWidth
                    services.preferences.values.appearanceOptions = look.options
                    show(services.notes)
                    write(services.view(for: .notes, size: size).frame(width: width, height: Theme.contentHeight).padding(Theme.margin).foregroundStyle(Theme.primary).background(Theme.ink).environment(\.colorScheme, .dark),
                          size: CGSize(width: width + Theme.margin * 2, height: Theme.contentHeight + Theme.margin * 2), to: folder.appending(path: "notes-\(name)-\(size == .half ? "half" : "full")-\(look.rawValue).png"))
                }
            }
        }
        for isChosen in [false, true] {
            let services = demoServices()
            if isChosen { services.notes.showDemo(opened(.loaded)) }
            write(Form { NotesSettings(model: services.notes, preferences: services.preferences) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 540, height: 720), to: folder.appending(path: "options-notes\(isChosen ? "-folder" : "").png"))
        }
    }

    /// Cards of every kind, side by side and alone, and what other programs are doing.
    private static func renderScript(to folder: URL) {
        func scene(_ name: String, isClosed: Bool = false, half: Bool = false, _ show: (Services) -> Void) {
            let services = demoServices(), size = CGSize(width: 760, height: isClosed ? 60 : 240)
            services.preferences.values.compactOrder = [.script]
            services.preferences.values.pages = [Page(left: .script, right: half ? .timer : nil)]
            (services.state.phase, services.state.pageIndex) = (isClosed ? .closed : .open, 0)
            show(services)
            write(NotchRootView(services: services).frame(width: size.width, height: size.height).background(alignment: .top) { Desktop() }, size: size, to: folder.appending(path: "script-\(name).png"))
        }
        for count in 1...4 {
            scene("\(count)") { $0.preferences.values.scriptOptions.commands = ScriptModel.samples.prefix(count).map(\.command) }
        }
        for (index, sample) in ScriptModel.samples.enumerated() { scene("half-\(index + 1)", half: true) { $0.preferences.values.scriptOptions.selectedID = sample.command.id } }
        let entries = ProgramProgress.samples()
        for half in [true, false] {
            let side = half ? "-half" : ""
            scene("progress\(side)", half: half) { $0.script.progress.loadDemo(entries) }
            for (index, name) in ["running", "bare", "failed", "done"].enumerated() { scene("progress-\(name)\(side)", half: half) { $0.script.progress.loadDemo([entries[index]]) } }
            scene("odd\(side)", half: half) { $0.script.showOddSamples() }
            scene("menu\(side)", half: half) { $0.script.showMenuSamples() }
        }
        scene("closed-chosen", isClosed: true) { _ in }
        scene("closed-symbol", isClosed: true) { $0.preferences.values.scriptOptions.selectedID = ScriptModel.samples[1].command.id }
        scene("closed-needs-you", isClosed: true) { $0.script.showOddSamples() }
        scene("closed-menu", isClosed: true) { $0.script.showMenuSamples() }
        for (index, name) in ["running", "bare"].enumerated() { scene("closed-\(name)", isClosed: true) { $0.script.progress.loadDemo([entries[index]]) } }
        scene("closed-failed", isClosed: true) { $0.script.progress.loadDemo([entries[2]], justOver: entries[2]) }
        scene("closed-done", isClosed: true) { $0.script.progress.loadDemo([entries[3]], justOver: entries[3]) }
        scene("closed-left", isClosed: true) { $0.preferences.values.keepsRightSideFree = true; $0.script.progress.loadDemo([entries[0]]) }
        for shows in [false, true] {
            let services = demoServices()
            services.preferences.values.scriptOptions.showsProgress = shows
            write(Form { ScriptSettings(model: services.script, preferences: services.preferences) }.formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 540, height: 1080), to: folder.appending(path: "script-settings\(shows ? "-progress" : "").png"))
        }
    }

    /// The whole page, with two of jpy's own shortcuts the same.
    private static func renderShortcuts(to folder: URL) {
        let services = demoServices(), key = HotKey(keyCode: 46, modifiers: [.control, .option])
        for action in [HotKeyCenter.Action.act(.microphone), .component(.clocks), .window(.leftHalf)] { services.preferences.values[shortcut: action] = key }
        services.preferences.values[shortcut: .act(.join)] = HotKey(keyCode: 38, modifiers: [.control, .option])
        write(Form { ShortcutsSettings(quick: services.quick, preferences: services.preferences) }.formStyle(.grouped).frame(width: 540, height: 960)
            .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark), size: CGSize(width: 540, height: 960), to: folder.appending(path: "shortcuts-clash.png"))
    }

    /// The large alert, as one display sees it.
    private static func renderMeetingAlert(to folder: URL) {
        func scene(_ name: String, minutesLate: Int = -1, count: Int = 1, showsDetails: Bool = true, title: String? = nil, place: String? = nil, look: Look? = look,
                   size: CGSize = CGSize(width: 1470, height: 956), locale: Locale = .current) {
            let services = demoServices(), calendar = services.calendar
            calendar.showDemoAlert(minutesLate: minutesLate, count: count, title: title, place: place)
            guard let card = MeetingAlertCard(events: calendar.alert.events, now: calendar.now, showsDetails: showsDetails, locale: locale) else { return }
            write(MeetingAlertView(card: card, canWaitForTheStart: calendar.alert.canWaitForTheStart(at: calendar.now), isStill: true)
                .environment(\.component, .calendar).appearance((look ?? .original).options, hasCamera: false).frame(width: size.width, height: size.height).background { Wallpaper() },
                size: size, to: folder.appending(path: "meeting-alert-\(name).png"))
        }
        scene("one")
        scene("early", minutesLate: -5)
        scene("now", minutesLate: 0)
        scene("late", minutesLate: 2)
        scene("several", count: 3)
        scene("many", count: 6)
        scene("unknown", showsDetails: false)
        for look in Look.allCases { scene("look-\(look.rawValue)", minutesLate: -3, look: look) }
        scene("german", minutesLate: -5, title: "Abstimmung der Donaudampfschifffahrtsgesellschaft über die Barrierefreiheit der neuen Anlegestellen im nächsten Frühjahr",
              place: "Besprechungsraum Harburg, Straße der Städtepartnerschaften 114, 21073 Hamburg", locale: Locale(identifier: "de_DE"))
        scene("small", minutesLate: -5, title: "Quarterly planning with everyone", size: CGSize(width: 720, height: 1024), locale: Locale(identifier: "en_US"))
        for isOneSided in [false, true] {
            let services = demoServices()
            (services.preferences.values.compactOrder, services.preferences.values.keepsRightSideFree) = ([.calendar], isOneSided)
            services.preferences.values.calendarOptions.showsTimeLeft = true
            services.calendar.showDemoCall(minutesLate: 12)
            write(NotchRootView(services: services).frame(width: 760, height: 60).background { Desktop() }, size: CGSize(width: 760, height: 60),
                  to: folder.appending(path: "meeting-left\(isOneSided ? "-left" : "").png"))
        }
        let waiting = Services(preferences: Preferences(defaults: nil), isDemo: true)
        for (name, size, width) in [("half", ActivitySize.half, Theme.halfWidth), ("full", .full, Theme.fullWidth)] {
            write(waiting.view(for: .calendar, size: size).frame(width: width, height: Theme.contentHeight).padding(Theme.margin).foregroundStyle(Theme.primary).background(Theme.ink).environment(\.colorScheme, .dark),
                  size: CGSize(width: width + Theme.margin * 2, height: Theme.contentHeight + Theme.margin * 2), to: folder.appending(path: "meeting-loading-\(name).png"))
        }
        let services = demoServices()
        services.preferences.values.calendarOptions.alert = .one
        write(Form { CalendarSettings(model: services.calendar, preferences: services.preferences) }.formStyle(.grouped).frame(width: 540, height: 900).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
              size: CGSize(width: 540, height: 900), to: folder.appending(path: "meeting-settings.png"))
    }

    /// One for each state, in Tools and nothing else.
    private static func showShortcuts(_ services: Services, _ states: [AppleShortcuts.DemoState], names: [String] = []) {
        services.preferences.values.toolsOptions.tools = []
        for (place, state) in states.enumerated() {
            let shortcut = AppleShortcut(id: AppleShortcut.demo[place].id, name: names.isEmpty ? AppleShortcut.demo[place].name : names[place])
            services.preferences.values.toolsOptions.add(shortcut)
            services.tools.shortcuts.showDemo(state, shortcut)
        }
    }

    private static func renderShortcutSettings(to folder: URL) {
        for (name, state) in [("list", nil), ("empty", .empty), ("unreadable", .unreadable), ("loading", .loading)] as [(String, AppleShortcuts.DemoState?)] {
            let services = demoServices()
            AppleShortcut.demo.prefix(2).forEach { services.preferences.values.toolsOptions.add($0) }
            state.map { services.tools.shortcuts.showDemo($0) }
            write(Form { ToolsSettings(model: services.tools, preferences: services.preferences) }.formStyle(.grouped).frame(width: 540, height: 900).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 540, height: 900), to: folder.appending(path: "shortcuts-\(name).png"))
        }
        for scrolling in PrompterOptions.Scrolling.allCases {
            let services = demoServices()
            services.preferences.values.prompterOptions.scrolling = scrolling
            write(Form { PrompterSettings(model: services.prompter, preferences: services.preferences) }.formStyle(.grouped).frame(width: 540, height: 900).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 540, height: 900), to: folder.appending(path: "scrolling-\(scrolling).png"))
        }
    }

    /// What Settings says about the calendar for rounds, for each answer of macOS.
    private static func renderRoundCalendar(to folder: URL) {
        for (name, access, failure) in [("off", nil, nil), ("adds", .writeOnly, nil), ("chooses", .granted, nil), ("asks", .notAsked, nil), ("denied", .denied, nil), ("failed", .granted, .calendarGone)] as [(String, CalendarAccess?, RoundFailure?)] {
            let keeper = RoundKeeper(SampleRoundCalendar(answer: access ?? .notAsked))
            keeper.failure = failure
            var options = TimerOptions()
            (options.keepsRounds, options.roundCalendar) = (access != nil, access != .granted ? nil : failure == nil ? "Focus" : "Gone")
            write(Form { RoundCalendarSettings(keeper: keeper, options: .constant(options)) }.formStyle(.grouped).frame(width: 540, height: 220)
                .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark), size: CGSize(width: 540, height: 220), to: folder.appending(path: "round-calendar-\(name).png"))
        }
    }

    /// Setups that come by themselves.
    private static func renderSetups(to folder: URL) {
        let services = demoServices()
        for name in ["Laptop", "Desk", "Work"] { services.preferences.values.addSetup(named: name) }
        services.preferences.values.setups[1].moment = SetupMoment(kind: .display)
        services.preferences.values.setups[2].moment = SetupMoment(kind: .hours)
        for (name, form) in [("timer", AnyView(TimerSettings(model: services.timer, preferences: services.preferences))), ("calendar", AnyView(CalendarSettings(model: services.calendar, preferences: services.preferences))), ("search", AnyView(QuickSettings(model: services.quick))), ("tools", AnyView(ToolsSettings(model: services.tools, preferences: services.preferences)))] {
            write(Form { form }.formStyle(.grouped).frame(width: 540, height: 1500).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 540, height: 1500), to: folder.appending(path: "options-\(name).png"))
        }
        write(SetupsView(preferences: services.preferences, navigation: SettingsNavigation()).frame(width: 540, height: 560)
            .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark), size: CGSize(width: 540, height: 560), to: folder.appending(path: "setups-moments.png"))
    }

    /// The panel as somebody meets it, half written, and after "Continue on GitHub".
    private static func renderFeedback(to folder: URL) {
        let bug = FeedbackDraft(kind: .bug, text: "The timer stops when I close the lid.\nI started 25 minutes, closed my MacBook, and ten minutes later it still said 24:58.")
        var sent = bug, picture: CGImage?
        sent.handedTo = .gitHub
        let services = demoServices()
        services.state.phase = .open
        let panel = offscreen(NotchRootView(services: services).frame(width: 760, height: 240).background { Desktop() }, size: CGSize(width: 760, height: 240))
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        picture = panel.contentView.flatMap(snapshot).flatMap { NSBitmapImageRep(data: $0)?.cgImage }
        for (name, draft) in [("bug", bug), ("idea", FeedbackDraft(kind: .idea)), ("sent", sent)] {
            let model = FeedbackModel(store: FeedbackStore(folder: .temporaryDirectory.appending(path: "jpy-feedback-scene")))
            model.loadDemo(draft, files: draft.kind == .bug ? [(.picture, picture), (.video, picture)] : [])
            write(FeedbackView(model: model) {}.environment(\.colorScheme, .dark), size: FeedbackView.size, to: folder.appending(path: "feedback-\(name).png"))
        }
    }

    /// Fills its frame as the camera picture does, with a border that shows what gets cut off.
    private struct MirrorSample: View {
        var body: some View {
            GeometryReader { proxy in
                let width = max(proxy.size.width, proxy.size.height * MirrorOptions.callAspect), height = width / MirrorOptions.callAspect
                ZStack {
                    Color(red: 0.32, green: 0.38, blue: 0.45)
                    Circle().fill(Color(red: 0.86, green: 0.7, blue: 0.58)).frame(width: height * 0.4).offset(y: -height * 0.1)
                    Ellipse().fill(Color(red: 0.2, green: 0.24, blue: 0.3)).frame(width: height * 0.9, height: height * 0.5).offset(y: height * 0.38)
                    Rectangle().strokeBorder(.yellow, lineWidth: 4)
                }
                .frame(width: width, height: height)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
        }
    }

    /// The top of a screen, so a picture shows where jpy lives.
    private struct Desktop: View {
        var body: some View {
            Wallpaper().overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.22)).frame(height: NotchMetrics.sample.height) }
        }
    }

    static func renderIconset(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let renderer = ImageRenderer(content: AppIcon())
                renderer.scale = CGFloat(points * scale) / 1024
                guard let image = renderer.cgImage else { continue }
                let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: name))
            }
        }
    }

    static func renderDiskImage(to folder: URL) {
        for scale in [1, 2] {
            let renderer = ImageRenderer(content: DiskImageBackground())
            renderer.scale = CGFloat(scale)
            guard let image = renderer.cgImage else { continue }
            let bitmap = NSBitmapImageRep(cgImage: image)
            bitmap.size = DiskImageBackground.size
            try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "background-\(scale).png"))
        }
    }

    static func demoServices() -> Services {
        let services = emptyServices()
        services.loadDemo()
        return services
    }

    private static func emptyServices() -> Services {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        guard let look else { return services }
        services.preferences.values.appearanceOptions = look.options
        // Graphite shows only on displays without a camera.
        if look.options.surface == .graphite { services.state.metrics = NotchMetrics(notchWidth: 180, height: 32, hasNotch: false, isFloating: look.options.outline == .floating, letters: look.options.letters) }
        return services
    }

    /// `JPY_LOOK=mono` draws every scene in that look.
    private static let look = ProcessInfo.processInfo.environment["JPY_LOOK"].flatMap(Look.init)

    /// `JPY_SCENES="window- quick"` draws only the scenes that start that way.
    private static let wanted = ProcessInfo.processInfo.environment["JPY_SCENES"]?.split(separator: " ")

    private static func write(_ view: some View, size: CGSize, to url: URL, isDark: Bool = true) {
        guard wanted?.contains(where: { url.lastPathComponent.hasPrefix($0) }) != false else { return }
        let window = offscreen(view, size: size)
        if !isDark { window.appearance = NSAppearance(named: .aqua) }
        let limit = Date().addingTimeInterval(10)
        repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.25)) } while Showroom.waiting > 0 && Date() < limit
        try? window.contentView.flatMap(snapshot)?.write(to: url)
    }

    /// The same for the running app, which goes on working meanwhile.
    static func picture(_ view: some View, size: CGSize) async -> Data? {
        let window = offscreen(view, size: size)
        try? await Task.sleep(for: .milliseconds(250))
        return window.contentView.flatMap(snapshot)
    }

    static func offscreen(_ view: some View, size: CGSize) -> NSWindow {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = CGRect(origin: .zero, size: size)
        window.appearance = NSAppearance(named: .darkAqua)
        host.layoutSubtreeIfNeeded()
        return window
    }

    static func snapshot(_ host: NSView) -> Data? {
        let size = host.bounds.size
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = size
        host.layer.map(applyTints)
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])
    }

    /// SwiftUI draws a symbol it shows more than once in white, and leaves the colour to a filter on the layer. Only the screen applies those.
    private static func applyTints(in layer: CALayer) {
        for case let filter as NSObject in layer.filters ?? [] where filter.value(forKey: "name") as? String == "multiplyColor" {
            guard let color = filter.value(forKey: "inputColor") else { continue }
            layer.sublayers?.forEach { tint($0, CFGetTypeID(color as CFTypeRef) == CGColor.typeID ? color as! CGColor : .white) }
        }
        layer.sublayers?.forEach(applyTints)
    }

    private static func tint(_ layer: CALayer, _ color: CGColor) {
        let scale: CGFloat = 4, bounds = CGRect(origin: .zero, size: layer.bounds.size)
        guard let context = CGContext(data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.translateBy(x: 0, y: bounds.height * scale)
        context.scaleBy(x: scale, y: -scale)
        layer.render(in: context)
        context.setBlendMode(.sourceIn)
        context.setFillColor(color)
        context.fill(bounds)
        (layer.contents, layer.contentsScale, layer.contentsGravity) = (context.makeImage(), scale, .resize)
    }
}
