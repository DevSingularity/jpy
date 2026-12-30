import AppKit
import SwiftUI
import Testing
@testable import JPYKit

@MainActor @Suite(.serialized) struct SettingsSearchTests {
    @Test func soundLeadsToTheRightRows() {
        let hits = SettingsIndex.hits(for: "sound")
        #expect(hits.first?.row == "Sound" && hits.first?.section == .component(.timer))
        #expect(hits.contains { $0.section == .component(.clipboard) && $0.row == "Play a sound when something is copied" })
    }

    @Test(arguments: [("fullscreen", "Hide in full screen"), ("celsius", "Temperature"), ("pomodoro", "Focus"), ("gap", "Space between windows"), ("launch", "Open at login"),
                      ("webcam", "Camera"), ("airpods", "Headphones connecting")])
    func otherWordsWorkToo(query: String, row: String) {
        #expect(SettingsIndex.hits(for: query).prefix(3).contains { $0.row == row })
    }

    @Test func pagesAreFoundByNameAndNonsenseIsNot() {
        #expect(SettingsIndex.hits(for: "weather").first?.section == .component(.weather))
        #expect(SettingsIndex.hits(for: "export").first?.section == .setups)
        #expect(SettingsIndex.hits(for: "qzxv").isEmpty)
        #expect(SettingsIndex.hits(for: " ").isEmpty)
        #expect(Set(SettingsIndex.rows.map(\.id)).count == SettingsIndex.rows.count)
    }

    /// The board has to say as much as it shows.
    @Test func theBoardIsSpoken() {
        let buttons = Set(Screen.settings(.pages).items().filter { $0.role == "AXButton" }.map(\.label))
        for label in ["Beside the camera, Timer", "Page 1, Calendar and Weather", "Calendar, left half of page 1", "Agents, whole page 3", "New page", "Notes, not in use"] {
            #expect(buttons.contains(label), "\(label) is missing from \(buttons.sorted())")
        }
    }

    @Test func theSearchFieldIsSpoken() {
        let view = SettingsView(services: Screen.demoServices(), navigation: SettingsNavigation())
        let items = AccessibilityTree.read(view, size: CGSize(width: 760, height: 1400))
        #expect(items.filter(\.lacksName).isEmpty)
        #expect(items.contains { $0.role == "AXTextField" && $0.label == "Search settings" })
    }

    @Test func aResultScrollsToItsRow() async throws {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        let navigation = SettingsNavigation()
        TestWindows.refusesOtherProcesses
        let host = NSHostingView(rootView: SettingsView(services: services, navigation: navigation))
        let window = offscreen(host, CGSize(width: 760, height: 420))
        let sound = try #require(SettingsIndex.hits(for: "sound").first)
        navigation.open(sound)
        #expect(navigation.section == .component(.timer))
        func spotlight(_ view: NSView) -> SpotlightView? { view as? SpotlightView ?? view.subviews.lazy.compactMap(spotlight).first }
        try await eventually("The row is marked") { spotlight(host)?.shown != nil }
        try await eventually("The search is over") { navigation.row == nil }
        func scrolls(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrolls) }
        #expect(scrolls(host).contains { $0.contentView.bounds.minY > 50 })
        _ = window
    }

    /// Never ordered in, so it does not reach the screen.
    @Test func closingSettingsStopsThePreview() async throws {
        TestWindows.refusesOtherProcesses
        let services = Screen.demoServices(), navigation = SettingsNavigation()
        navigation.section = .component(.system)
        let window = SettingsWindow(services: services, navigation: navigation)
        window.layoutIfNeeded()
        try await eventually("the preview shows") { services.isShown(.system) }
        window.close()
        try await eventually("the preview stops") { !services.isShown(.system) }
    }
}
