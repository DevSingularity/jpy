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

    /// Reads the real pages, so a renamed option cannot leave a result that leads nowhere.
    @Test func everyRowIsOnItsPage() async throws {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        // The shelf offers this only where drags are watched.
        services.shelf.onDrag = { _ in }
        let rows = Dictionary(grouping: SettingsIndex.rows, by: \.section)
        await SettingsRows.describing {
            let pages = rows.keys.map { section in
                let navigation = SettingsNavigation()
                navigation.section = section
                navigation.showsMore = true
                let host = NSHostingView(rootView: SettingsPage(services: services, navigation: navigation))
                return (section, host, offscreen(host, CGSize(width: 760, height: 560)))
            }
            var missing: [String] = [], waiting = pages
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(200))
                missing = []
                waiting.removeAll { section, host, _ in
                    let texts = Set(SettingsRows.texts(in: host).map(\.text))
                    let absent = rows[section, default: []].compactMap(\.row).filter { !texts.contains($0) }
                    missing += absent.map { "\(section.title): \($0)" }
                    return absent.isEmpty
                }
                if waiting.isEmpty { break }
            }
            #expect(missing.isEmpty, "Not on their pages: \(missing.sorted().joined(separator: ", "))")
        }
    }

    @Test(arguments: SettingsSection.main) func everythingHasAName(section: SettingsSection) {
        let items = Screen.settings(section).items()
        #expect(items.count > 3)
        let nameless = items.filter(\.lacksName)
        #expect(nameless.isEmpty, "\(nameless.map { "\($0.role) \($0.value) at \($0.frame)" })")
    }

    /// The board has to say as much as it shows.
    @Test func theBoardIsSpoken() {
        let buttons = Set(Screen.settings(.pages).items().filter { $0.role == "AXButton" }.map(\.label))
        for label in ["Beside the camera, Timer", "Page 1, Calendar and Weather", "Calendar, left half of page 1", "Agents, whole page 3", "New page", "Notes, not in use"] {
            #expect(buttons.contains(label), "\(label) is missing from \(buttons.sorted())")
        }
    }

    @Test func aResultScrollsToItsRow() async throws {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        let navigation = SettingsNavigation()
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
}
