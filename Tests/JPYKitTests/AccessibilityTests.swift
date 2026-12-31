import SwiftUI
import Testing
@testable import JPYKit

/// Something VoiceOver can read, drawn off screen with sample data.
@MainActor struct Screen: @MainActor CustomTestStringConvertible {
    let name: String
    let size: CGSize
    let view: @MainActor () -> AnyView

    var testDescription: String { name }

    static func panel(_ name: String, height: CGFloat = 240, _ change: @escaping @MainActor (Services) -> Void) -> Screen {
        Screen(name: name, size: CGSize(width: 760, height: height)) {
            let services = demoServices()
            services.state.phase = .open
            change(services)
            return AnyView(NotchRootView(services: services))
        }
    }

    static func settings(_ section: SettingsSection) -> Screen {
        Screen(name: "settings of \(section.title)", size: CGSize(width: 560, height: 1400)) {
            let navigation = SettingsNavigation(), services = demoServices()
            navigation.section = section
            navigation.showsMore = true
            // The shelf offers an option only where drags are watched.
            services.shelf.onDrag = { _ in }
            return AnyView(SettingsPage(services: services, navigation: navigation))
        }
    }

    static func half(_ activity: ActivityID) -> Screen {
        panel("\(activity.rawValue), half") { $0.preferences.values.pages = [Page(left: activity, right: activity == .devices ? .countdown : .devices)] }
    }

    static func demoServices() -> Services {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        return services
    }

    static let editors: [Screen] = [
        panel("date form") { $0.state.solo = .countdown; $0.countdown.edit($0.countdown.items[0]) },
        panel("time passed") { $0.state.solo = .countdown; $0.countdown.pageForNow = .passed },
        panel("script editor") { $0.state.solo = .prompter; $0.prompter.isEditing = true },
        panel("reading speed") { $0.state.solo = .prompter; $0.prompter.pane = .pace },
    ]
    /// What people meet while using a component, beyond the sample page.
    static let working: [Screen] = [
        panel("timer, setting") { $0.state.solo = .timer; $0.timer.cancelTimer() },
        panel("timer, setting, half") { $0.preferences.values.pages = [Page(left: .timer)]; $0.timer.cancelTimer(); $0.timer.isFocusing = true },
        panel("timer, naming, half") { $0.preferences.values.pages = [Page(left: .timer, right: .notes)]; $0.timer.cancelTimer(); ($0.timer.isFocusing, $0.timer.isNaming) = (true, true) },
        panel("timer, a round with a name") { $0.state.solo = .timer; $0.timer.startFocus(minutes: 25, on: "Quarterly report") },
        panel("timer, a round that is not in the calendar") { $0.state.solo = .timer; $0.timer.showDemoEnd(of: .focus(minutes: 25), on: "Quarterly report"); $0.timer.keeper.failure = .refused },
        panel("timer, several") { $0.state.solo = .timer; $0.timer.showDemoOthers([("Pasta", 10, 245), (nil, 45, 0)]) },
        panel("timer, several, naming, half") { $0.preferences.values.pages = [Page(left: .timer, right: .notes)]; $0.timer.showDemoOthers([("Pasta", 10, 245)], shows: 0); $0.timer.startNaming() },
        panel("timer, one more, half") { $0.preferences.values.pages = [Page(left: .timer, right: .notes)]; $0.timer.add() },
        panel("timer, paused") { $0.state.solo = .timer; $0.timer.pauseTimer() },
        panel("stopwatch") { $0.state.solo = .timer; $0.timer.mode = .stopwatch },
        panel("clock list") { $0.state.solo = .clocks; $0.clocks.fullViewForNow = .list },
        panel("city search") { $0.state.solo = .clocks; $0.clocks.beginAdding() },
        panel("new event") { $0.state.solo = .calendar; $0.calendar.draft = .init(text: "Lunch 1pm") },
        panel("another day") { $0.state.solo = .calendar; $0.calendar.move(by: 1) },
        panel("new task, half") { $0.preferences.values.pages = [Page(left: .tasks, right: .devices)]; $0.tasks.entryText = "Call Ana" },
        panel("month") { $0.state.solo = .calendar; $0.calendar.toggleMonth() },
        panel("event") { $0.state.solo = .calendar; $0.calendar.showDemoEvent() },
        panel("task note") { services in
            services.state.solo = .tasks
            services.tasks.items.first { $0.note != nil }.map(services.tasks.toggleNote)
        },
        panel("completed task") { $0.state.solo = .tasks; $0.tasks.toggle($0.tasks.items[0]) },
        panel("five tools") { $0.state.solo = .tools; $0.preferences.values.toolsOptions.tools = [.awake, .color, .microphone, .disks, .plainText] },
        panel("waiting session") { $0.state.solo = .agents; $0.agents.showDemoWaiting() },
        panel("new tools") { $0.state.solo = .tools; $0.preferences.values.toolsOptions.tools = [.keyboard, .microphone, .awake] },
        panel("keyboard locked") { $0.state.solo = .tools; $0.tools.keyboard.showDemo(secondsLeft: 45) },
        panel("keyboard lock needs access") { $0.state.solo = .tools; $0.tools.keyboard.showDemo(trouble: .needsAccess) },
        panel("speed test") { $0.state.solo = .system; $0.system.speed.isShown = true },
        panel("speed test runs") { $0.state.solo = .system; $0.system.speed.isShown = true; $0.system.speed.loadDemo(.running) },
        panel("headphones away") { $0.state.solo = .devices; $0.devices.showDemo(.away) },
        panel("devices while charging") { $0.state.solo = .devices; $0.hardware.showDemo(ChargerDetails(watts: 68, fullAt: Date())) },
        panel("devices just plugged in") { $0.state.solo = .devices; $0.hardware.showDemo(ChargerDetails(watts: 68)) },
        panel("headphones failed") { $0.state.solo = .devices; $0.devices.showDemo(.failed) },
        panel("own shortcuts") { services in
            services.state.solo = .tools
            AppleShortcut.demo.prefix(3).forEach { services.preferences.values.toolsOptions.add($0) }
            services.tools.shortcuts.showDemo(.running)
            services.tools.shortcuts.showDemo(.gone, AppleShortcut.demo[1])
        },
        panel("waits for a voice") { $0.state.solo = .prompter; $0.prompter.showDemoTalk(false) },
        panel("language is missing") { $0.state.solo = .prompter; $0.prompter.showDemoProblem(.languageMissing("Nepali")) },
        panel("switches") { $0.state.solo = .tools; $0.preferences.values.toolsOptions.tools = [.darkMode, .desktopIcons] },
        panel("six tools, half") { $0.preferences.values.pages = [Page(left: .tools, right: .devices)]; $0.preferences.values.toolsOptions.tools = [.darkMode, .desktopIcons, .awake] },
        panel("selected files") { $0.state.solo = .shelf; $0.shelf.selectAll() },
        panel("cleared shelf") { $0.state.solo = .shelf; $0.shelf.clear() },
        panel("no script") { $0.state.solo = .prompter; $0.prompter.text = "" },
        panel("date from an event") { $0.state.solo = .countdown; $0.countdown.add(CountdownWish(title: "Dinner", day: $0.countdown.today.adding(9))) },
        panel("removed date") { $0.state.solo = .countdown; $0.countdown.delete($0.countdown.items[0].id) },
        panel("captured pictures") { $0.state.solo = .capture; $0.capture.loadDemo(reading: nil) },
        panel("captured code, half") { $0.preferences.values.pages = [Page(left: .capture, right: .devices)]; $0.capture.loadDemo(reading: CaptureDemo.link) },
        panel("nothing captured") { $0.state.solo = .capture; $0.capture.loadDemo(reading: nil, isEmpty: true) },
        panel("capture without access") { $0.state.solo = .capture; $0.capture.loadDemo(reading: nil, needsPermission: true) },
        panel("capture failed") { $0.state.solo = .capture; $0.capture.loadDemo(reading: nil, problem: .noText) },
        panel("capture counting down") { $0.state.solo = .capture; $0.capture.loadDemo(reading: nil, phase: .waiting(4)) },
        Screen(name: "mirror controls", size: CGSize(width: Theme.fullWidth, height: Theme.contentHeight)) {
            AnyView(MirrorControls(model: MirrorModel(), size: .full))
        },
        panel("scenes") { $0.state.solo = .windows; $0.windows.scenes.showDemo(.init(text: "4 of 5 windows placed"), step: .windows) },
        panel("scenes, half") { $0.preferences.values.pages = [Page(left: .windows, right: .devices)]; $0.windows.scenes.showDemo(.init(text: "4 of 5 windows placed"), step: .windows) },
        panel("no scenes, half") { $0.preferences.values.pages = [Page(left: .windows, right: .devices)]; $0.windows.scenes.showDemo(nil, list: []) },
        panel("naming a scene, half") { $0.preferences.values.pages = [Page(left: .windows, right: .devices)]; $0.windows.scenes.startNaming() },
        Screen(name: "windows without access", size: CGSize(width: Theme.fullWidth, height: Theme.contentHeight)) {
            AnyView(WindowsView(model: WindowsModel(preferences: Preferences(defaults: nil)), state: NotchState(), size: .full))
        },
    ]
    static let search = panel("search", height: 440) { $0.state.tall = .quick }
    static let clipboard = panel("clipboard history", height: 440) { $0.state.tall = .clipboard }
    static let welcome = WelcomeStep.allCases.map { step in
        Screen(name: "welcome, \(step)", size: WelcomeView.size) { AnyView(WelcomePreview(step: step)) }
    }
    static let components = ActivityID.allCases.flatMap { activity in
        [panel(activity.rawValue) { $0.state.solo = activity }, half(activity)]
    }

    static let inPanel = components + editors + working + [search, clipboard]
    static let all = inPanel + welcome

    func items() -> [AXItem] { AccessibilityTree.read(view(), size: size) }
}

@MainActor @Suite struct AccessibilityTests {
    /// Six weeks leave a day 17 points, so arrow keys walk the month too.
    /// The rest is what is left in folders with another owner. Lower a number once it is fixed. Never raise one.
    private static let nameless: [String: Int] = [:]
    private static let small = ["weather": 2, "weather, half": 2, "month": 42]

    @Test(arguments: Screen.inPanel) func everythingHasANameAndRoomToHitIt(_ screen: Screen) {
        let items = screen.items()
        #expect(!items.isEmpty, "The accessibility tree is empty, so this checked nothing.")
        expectNames(in: items, of: screen)
        // Text fields are easier to hit than they say, because the space around them takes clicks too.
        let small = items.filter { ["AXButton", "AXMenuButton", "AXPopUpButton"].contains($0.role) && min($0.frame.width, $0.frame.height) < 23.5 }
        #expect(small.count <= Self.small[screen.name, default: 0], "\(small.map { "\($0.label) \($0.frame.size)" })")
    }

    /// Their controls are the system's own, so only the names are ours.
    @Test(arguments: Screen.welcome) func windowsHaveNames(_ screen: Screen) { expectNames(in: screen.items(), of: screen) }

    private func expectNames(in items: [AXItem], of screen: Screen) {
        let found = items.filter(\.lacksName)
        #expect(found.count <= Self.nameless[screen.name, default: 0], "\(found.map { "\($0.role) \($0.value) at \($0.frame)" })")
    }

    @Test func timerLooksTheSameEverywhere() {
        #expect(ActivityID.timer.symbol == "timer" && ActivityID.timer.outline == "timer" && GlobalAction.focus.symbol == ActivityID.timer.symbol)
    }

    @Test func oneThingHasOneName() {
        let services = Screen.demoServices()
        func labels(_ activity: ActivityID, _ size: ActivitySize) -> [String] {
            AccessibilityTree.read(services.view(for: activity, size: size), size: CGSize(width: size == .half ? Theme.halfWidth : Theme.fullWidth, height: Theme.contentHeight)).map(\.label)
        }
        services.calendar.showDemoEvent()
        #expect(labels(.calendar, .full).contains("Write a note"))
        #expect(labels(.clocks, .half).contains("Show planner"))
        services.clocks.fullViewForNow = .list
        #expect(labels(.clocks, .full).contains("Show planner"))
    }

    @Test func theCheckNoticesAMissingName() {
        let view = HStack {
            Button {} label: { Image(systemName: "curlybraces") }
            Button {} label: { Circle().frame(width: 20, height: 20) }
            Button("Named") {}
        }
        #expect(AccessibilityTree.read(view, size: CGSize(width: 200, height: 60)).filter(\.lacksName).count == 2)
    }

    @Test func valuesAreSpoken() throws {
        let devices = Screen.panel("devices") { $0.state.solo = .devices; $0.preferences.values.devicesOptions.warnBelow = 35 }.items()
        #expect(devices.first { $0.label == "Desk mouse" }?.value == "34 percent, low, About 10h of use left")
        #expect(devices.first { $0.label == "Maya's earbuds" }?.value == "Left 82 percent, Right 76 percent, Case 40 percent")

        let script = try #require(Screen.panel("script") { $0.state.solo = .prompter }.items().first { $0.label == "Script" })
        #expect(!script.value.isEmpty && script.actions.contains("increment") && script.actions.contains("press"))
        #expect(script.frame.height <= Theme.contentHeight)

        let clocks = Screen.panel("clocks") { $0.state.solo = .clocks }.items()
        #expect(clocks.first { $0.label == "Time to compare" }?.value == "Today, 8:30 AM")
        let tape = Screen.working[0].items().first { $0.label.hasPrefix("Timer length") }
        #expect(tape?.value == "25 minutes" && tape?.actions.contains("increment") == true)

        let welcome = Screen.welcome[3].items()
        #expect(welcome.contains { $0.label.hasPrefix("Search") && $0.value == "Not tried yet" })
    }

    @Test func onlyAChoiceIsCalledSelected() {
        let form = Screen.editors[0].items()
        #expect(form.first { $0.label == "Save" }?.isSelected == false)
        #expect(form.first { $0.label == "Trip" }?.isSelected == true)
        #expect(form.first { $0.label == "Birthday" }?.isSelected == false)
    }
}

@MainActor @Suite struct ContrastTests {
    private typealias RGB = SIMD3<Double>

    private func rgba(_ color: Color, increased: Bool) -> (RGB, Double) {
        Theme.$forcedContrast.withValue(increased) {
            guard let color = NSColor(color).usingColorSpace(.sRGB) else { return (RGB(), 0) }
            return (RGB(color.redComponent, color.greenComponent, color.blueComponent), color.alphaComponent)
        }
    }

    private func over(_ background: RGB, _ color: Color, opacity: Double = 1, increased: Bool = false) -> RGB {
        let (top, alpha) = rgba(color, increased: increased)
        return top * alpha * opacity + background * (1 - alpha * opacity)
    }

    /// WCAG 2.
    private func ratio(_ a: RGB, _ b: RGB) -> Double {
        func light(_ color: RGB) -> Double {
            func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
        }
        let (high, low) = (max(light(a), light(b)), min(light(a), light(b)))
        return (high + 0.05) / (low + 0.05)
    }

    /// The lightest part of a tile, where white text has the least contrast.
    private let tile = RGB(repeating: 0.125)
    private let tints: [(String, Color)] = [
        ("red", Theme.red), ("orange", Theme.orange), ("yellow", Theme.yellow), ("green", Theme.green), ("cyan", Theme.cyan), ("blue", Theme.blue), ("violet", Theme.violet), ("brand", Theme.brand),
    ]

    @Test(arguments: [false, true]) func textIsReadable(increased: Bool) {
        let raised = over(tile, Theme.raised, increased: increased), hovered = over(tile, Theme.raisedHover, increased: increased)
        for (name, background) in [("tile", tile), ("raised", raised), ("hovered", hovered)] {
            #expect(ratio(over(background, Theme.primary), background) >= 4.5, "primary on \(name)")
            #expect(ratio(over(background, Theme.secondary, increased: increased), background) >= 4.5, "secondary on \(name)")
        }
        for (name, background) in [("tile", tile), ("raised", raised)] {
            #expect(ratio(over(background, Theme.tertiary, increased: increased), background) >= 4.5, "tertiary on \(name)")
        }
    }

    @Test func coloursAreReadable() {
        for (name, tint) in tints {
            #expect(ratio(over(tile, tint), tile) >= 4.5, "\(name) on a tile")
            #expect(ratio(over(tile, tint), RGB()) >= 4.5, "black on \(name)")
            // Bars and rings fade to this at the bottom.
            #expect(ratio(over(tile, tint, opacity: 0.62), tile) >= 2.5, "\(name) at the end of a bar")
        }
    }

    @Test func disabledIsStillReadable() {
        #expect(ratio(over(tile, Theme.primary, opacity: Theme.disabled), tile) >= 4.5)
        #expect(ratio(over(tile, Theme.secondary, opacity: Theme.disabled), tile) >= 3)
    }

    @Test func increaseContrastDoes() {
        for color in [Theme.secondary, Theme.tertiary, Theme.raised, Theme.raisedHover, Theme.track] {
            #expect(rgba(color, increased: true).1 > rgba(color, increased: false).1)
        }
    }
}
