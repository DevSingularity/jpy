import Foundation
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

    @Test func oneUnreadablePreferenceOnlyLosesItself() {
        let values = Preferences.decode(Data(#"{"hoverDelay":0.5,"display":"projector"}"#.utf8))
        #expect(values.hoverDelay == 0.5)
        #expect(values.display == .notch)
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
        #expect(Set(actions.map(\.id)).count == actions.count)
        #expect(actions.allSatisfy { HotKeyCenter.Action(id: $0.id) == $0 })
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
        connections.disconnect(.github)
        #expect(connections.token(for: .github) == nil && store.secret(for: .github) == nil)
    }

    @Test func calendarLinksOpenInCalendar() {
        #expect(CalendarLink.subscription(from: "https://a.com/x.ics")?.absoluteString == "webcal://a.com/x.ics")
        #expect(CalendarLink.subscription(from: "file:///etc/passwd") == nil)
    }

    @MainActor @Test func powerAlertsHaveTheirOwnSwitch() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.preferences.values.showsHUD = false
        for (name, event) in HardwareMonitor.demoEvents {
            services.hud.show(event)
            #expect((services.visibleHUD != nil) == (name == "power"))
        }
    }

    @MainActor @Test func swipingWorksAfterPagesAreRemoved() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.state.pageIndex = 3
        services.preferences.values.pages.removeLast(2)
        services.step(by: -1)
        #expect(services.state.pageIndex == 0)
    }
}
