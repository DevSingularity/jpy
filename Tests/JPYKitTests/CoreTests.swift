import AppKit
import Foundation
import Security
import Testing
@testable import JPYKit

@Suite struct CoreTests {
    @Test func savedPreferencesKeepNewDefaults() {
        let values = Preferences.decode(Data(#"{"hoverDelay":0.5}"#.utf8))
        #expect(values.hoverDelay == 0.5)
        #expect(values.pages.count == PreferenceValues().pages.count)
    }

    @Test func unreadablePreferencesFallBack() {
        #expect(Preferences.decode(Data("nope".utf8)).opensOnHover)
        #expect(!Preferences.decode(Data(#"{"pages":[]}"#.utf8)).pages.isEmpty)
    }

    @Test func clearedShortcutStaysCleared() {
        var values = PreferenceValues()
        values.quickShortcut = nil
        let restored = Preferences.decode(Preferences.encode(values))
        #expect(restored.quickShortcut == nil)
        #expect(restored == values)
    }

    @MainActor @Test func changesAreWrittenOnceAndOnQuit() async throws {
        let defaults = MemoryDefaults()
        let preferences = Preferences(defaults: defaults)
        preferences.values.hoverDelay = 0.4
        #expect(defaults.data(forKey: Preferences.key) == nil)
        preferences.flush()
        #expect(Preferences(defaults: defaults).values.hoverDelay == 0.4)
        preferences.values.hoverDelay = 0.7
        try await eventually("saved by itself") { Preferences(defaults: defaults).values.hoverDelay == 0.7 }
    }

    /// Every option that is a switch, a number or a list, changed the moment before jpy quits. Words are checked where they belong.
    @MainActor @Test func everyChoiceSurvivesARestart() {
        let defaults = MemoryDefaults(), preferences = Preferences(defaults: defaults), usual = PreferenceValues()
        let services = Services(preferences: preferences, isDemo: true), app = AppDelegate(isDemo: true, services: services)
        for (path, value) in usual.fields where !["setups", "activeSetup"].contains(path) {
            let changed: Any? = switch value {
            case _ where path == "systemOptions.refresh": SystemRefresh.relaxed.rawValue
            case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID(): !number.boolValue
            case let number as NSNumber: number.doubleValue + 1
            case let list as [Any] where !list.isEmpty: Array(list.dropLast())
            default: nil
            }
            let before = preferences.values
            guard let changed else { continue }
            preferences.values = before.setting([path: changed])
            #expect(preferences.values != before, "\(path) took no other value")
        }
        let chosen = preferences.values
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(chosen != usual && Preferences(defaults: defaults).values == chosen)
    }

    @Test func oneUnreadablePreferenceOnlyLosesItself() {
        let values = Preferences.decode(Data(#"{"hoverDelay":0.5,"display":"projector"}"#.utf8))
        #expect(values.hoverDelay == 0.5)
        #expect(values.display == .notch)
    }

    @Test func anUnknownOptionKeepsOtherOptionsInTheSameComponent() {
        let values = Preferences.decode(Data(#"{"notesOptions":{"textSize":"futureSize","counter":"characters","checksSpelling":true}}"#.utf8))
        #expect(values.notesOptions.textSize == .standard)
        #expect(values.notesOptions.counter == .characters)
        #expect(values.notesOptions.checksSpelling)
        let names = Preferences.decode(Data(#"{"clocksOptions":{"homeName":"Mum's","timeFormat":"decimal"}}"#.utf8))
        #expect(names.clocksOptions.homeName == "Mum's", "What a person typed cannot be chosen again.")
    }

    @Test func absurdNumbersOnlyLoseThemselves() {
        let values = Preferences.decode(Data(#"{"focusMinutes":9000000000000000000,"calendarOptions":{"notice":9000000000000000000},"places":[{"name":"x","region":"","latitude":1e300,"longitude":0}],"hoverDelay":0.5}"#.utf8))
        #expect(values.focusMinutes == 25 && values.calendarOptions.notice == 15 && values.places.count == 1 && values.places[0].name != "x")
        #expect(values.hoverDelay == 0.5)
    }

    @Test func aComponentThisVersionLacksOnlyLosesItsPlace() {
        let id = "6F9619FF-8B86-D011-B42D-00CF4FC964FF"
        func page(_ halves: String) -> String { #"{"id":"\#(id)",\#(halves)}"# }
        let pages = [#""left":"notes","right":"hologram""#, #""left":"hologram","right":"clocks""#, #""left":"hologram""#, #""left":"timer","right":"tasks""#].map(page)
        let saved = #"{"pages":[\#(pages.joined(separator: ","))],"pinned":["hologram","shelf"],"compactOrder":["timer","hologram"],"hologramOptions":{"size":3},"hoverDelay":0.5}"#
        let values = Preferences.decode(Data(saved.utf8))
        #expect(values.pages.map(\.left) == [.notes, .clocks, .timer])
        #expect(values.pages.map(\.right) == [nil, nil, .tasks])
        #expect(values.pinned == [.shelf] && values.compactOrder == [.timer] && values.hoverDelay == 0.5)
        #expect(!Preferences.decode(Data(#"{"pages":[\#(page(#""left":"hologram""#))]}"#.utf8)).pages.isEmpty)
    }

    @Test func threeComponentsShowWhileClosed() {
        var values = PreferenceValues()
        values.compactOrder = [.timer, .agents, .calendar]
        #expect(values.replacedWhileClosed(by: .clocks) == .calendar)
        values.setShowsWhileClosed(.clocks, true)
        #expect(values.compactOrder == [.clocks, .timer, .agents])
        #expect(values.replacedWhileClosed(by: .clocks) == nil)
    }

    @MainActor @Test func aRunningTimerComesBeforeTheClocks() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values.compactOrder = [.clocks, .timer]
        #expect(services.compactItems.map(\.activity) == [.timer, .clocks])
    }

    @Test func offPagesKeepsTheOtherPlaces() {
        var values = PreferenceValues()
        values.takeOffPages(.timer)
        #expect(!values.isOnPage(.timer))
        #expect(values.showsWhileClosed(.timer))
    }

    @Test func leadingTextWidensTheIsland() {
        var item = CompactItem(activity: .clocks, symbol: "globe", tint: .white, text: "9:41")
        let narrow = NotchLayout.closed(.sample, items: [item], hud: nil).wing
        item.leading = "NYC 12:41 PM"
        #expect(NotchLayout.closed(.sample, items: [item], hud: nil).wing > narrow)
    }

    @Test(arguments: [nil, "CPU 7%"]) func theClosedNotchStaysWhereItIsWhileAPercentageChanges(leading: String?) {
        let sizes = ["7%", "12%", "85%"].map { text in
            let item = CompactItem(activity: .system, symbol: "cpu", tint: Theme.green, text: text, leading: leading.map { _ in "CPU " + text })
            return NotchLayout.closed(.sample, items: [item], hud: nil).size
        }
        #expect(Set(sizes.map(\.width)).count == 1)
    }

    @MainActor @Test func onlyAnOpenScriptIsHiddenFromCapture() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.state.solo = .prompter
        #expect(!services.hidesFromCapture)
        services.state.phase = .open
        #expect(services.hidesFromCapture)
        services.state.solo = .notes
        #expect(!services.hidesFromCapture)
        services.state.solo = .prompter
        services.preferences.values.prompterOptions.hidesFromScreenSharing = false
        #expect(!services.hidesFromCapture)
    }

    @Test func everyShortcutHasItsOwnNumber() {
        let actions = HotKeyCenter.Action.allCases
        var numbers = HotKeyCenter.Numbers()
        #expect(Set(actions.map { numbers.number(of: $0) }).count == actions.count)
        #expect(actions.allSatisfy { numbers.action(numbers.number(of: $0)) == $0 })
    }

    @Test func idleIslandMatchesTheNotch() {
        let layout = NotchLayout.closed(.sample, items: [], hud: nil)
        #expect(layout.size == CGSize(width: 180, height: 32))
        #expect(layout.windowSize == layout.size)
    }

    @Test func secondActivityGetsABubble() {
        let item = CompactItem(activity: .timer, symbol: "timer", tint: .white, text: "24:59")
        #expect(!NotchLayout.closed(.sample, items: [item], hud: nil).hasBubble)
        #expect(NotchLayout.closed(.sample, items: [item, item], hud: nil).hasBubble)
    }

    @Test func swipeFiresOncePerGesture() {
        var tracker = SwipeTracker()
        #expect(tracker.add(dx: -20, dy: 0) == nil)
        #expect(tracker.add(dx: -20, dy: 0) == .left)
        #expect(tracker.add(dx: -60, dy: 0) == nil)
    }

    @Test func addingFillsAHalfBeforeANewPage() {
        var values = PreferenceValues()
        values.pages = [Page(left: .calendar, right: nil), Page(left: .agents, right: nil)]
        values.add(.notes)
        #expect(values.pages[0].right == .notes)
        values.add(.tasks)
        #expect(values.pages.count == 3)
        values.add(.tasks)
        #expect(values.pages.count == 3)
    }

    @Test func removingLeavesNothingRunning() {
        var values = PreferenceValues()
        values.remove(.calendar)
        #expect(!values.inUse.contains(.calendar))
        #expect(values.pages[0].left == .weather)
        ActivityID.allCases.forEach { values.remove($0) }
        #expect(values.pages.count == 1)
    }

    @MainActor @Test func tokensAreForgottenOnDisconnect() throws {
        let store = MemorySecretStore()
        let connections = Connections(store: store, defaults: nil)
        try connections.connect(.github, token: "t")
        #expect(connections.token(for: .github) == "t")
        try connections.disconnect(.github)
        #expect(connections.token(for: .github) == nil && store.secret(for: .github) == nil)
    }

    @MainActor @Test func failedDisconnectStaysConnected() throws {
        struct StuckStore: SecretStore {
            func secret(for connector: ConnectorID) -> String? { "t" }
            func setSecret(_ secret: String?, for connector: ConnectorID) throws { if secret == nil { throw KeychainError(status: errSecInteractionNotAllowed) } }
        }
        let connections = Connections(store: StuckStore(), defaults: nil)
        try connections.connect(.github, token: "t")
        #expect(throws: KeychainError.self) { try connections.disconnect(.github) }
        #expect(connections.connected == [.github] && connections.token(for: .github) == "t")
    }

    @Test func dataFolderIsClosedToOtherAccounts() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "jpy-folder-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func mode(_ url: URL) throws -> Int? { try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int }
        let new = root.appending(path: "new"), old = root.appending(path: "old")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        for folder in [new, old] {
            AppFolder.makePrivate(folder)
            #expect(try mode(folder) == 0o700)
        }
    }

    @Test func calendarLinksOpenInCalendar() {
        #expect(CalendarLink("https://a.com/x.ics") == .paste("https://a.com/x.ics"))
        #expect(CalendarLink("webcal://a.com/x.ics?key=1") == .open(URL(string: "webcal://a.com/x.ics?key=1")!))
        #expect(CalendarLink("http://a.com/x.ics") == nil)
        #expect(CalendarLink("file:///etc/passwd") == nil)
    }

    @MainActor @Test func onlyVolumeAndBrightnessWaitForReplacingTheirs() {
        for (name, event) in HardwareMonitor.demoEvents {
            let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
            #expect(!services.preferences.values.showsLevels)
            services.hud.show(event)
            #expect((services.visibleHUD != nil) == !["volume", "brightness"].contains(name), "\(name)")
        }
    }

    @Test func volumeAndBrightnessComeWithReplacingTheirs() throws {
        var values = PreferenceValues()
        #expect(values.showsHUD && values.showsChargingHUD && !values.showsLevels)
        values.showsHUD = false
        values.replacesSystemAlerts = true
        #expect(values.showsLevels && values.replacesSystemAlerts)
        values.hudOptions.showsLevels = false
        #expect(!values.replacesSystemAlerts)
        #expect(Preferences.decode(Preferences.encode(values)) == values)
    }

    @Test(arguments: [true, false]) func olderPreferencesKeepTheirVolumeAlerts(wereOn: Bool) throws {
        var values = PreferenceValues()
        values.showsHUD = wereOn
        var saved = try #require(Preferences.object(values))
        saved["hudOptions"] = [String: Any]()
        #expect(Preferences.decode(try JSONSerialization.data(withJSONObject: saved)).showsLevels == wereOn)
        #expect(!Preferences.decode(Preferences.encode(PreferenceValues())).showsLevels)
    }

    @MainActor @Test func swipingWorksAfterPagesAreRemoved() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.state.pageIndex = 3
        services.preferences.values.pages.removeLast(2)
        services.step(by: -1)
        #expect(services.state.pageIndex == 0)
    }
}
