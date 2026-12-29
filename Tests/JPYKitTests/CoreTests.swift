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
}
