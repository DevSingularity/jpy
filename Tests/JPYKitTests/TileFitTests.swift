import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// A component that needs more room than its tile pushes it over the edge, and out of line with its neighbour.
@MainActor @Suite struct TileFitTests {
    @Test(arguments: ActivityID.allCases, AppearanceOptions.Letters.allCases) func everyComponentFitsItsTile(activity: ActivityID, letters: AppearanceOptions.Letters) {
        let services = Screen.demoServices()
        services.preferences.values.appearanceOptions.letters = letters
        expectFit(services, activity)
    }

    @Test(arguments: AppearanceOptions.Letters.allCases) func projectsAndAUsedUpLimitFitToo(letters: AppearanceOptions.Letters) {
        let services = Screen.demoServices()
        services.preferences.values.appearanceOptions.letters = letters
        services.agents.showDemoReached()
        for tool in AgentTool.allCases {
            services.preferences.values.agentsOptions.moveFirst(tool)
            for chart in AgentsOptions.Chart.allCases {
                services.preferences.values.agentsOptions.chart = chart
                expectFit(services, .agents)
            }
        }
    }

    @Test(arguments: AppearanceOptions.Letters.allCases) func asManyTimersAsThereCanBeFit(letters: AppearanceOptions.Letters) {
        let services = Screen.demoServices()
        services.preferences.values.appearanceOptions.letters = letters
        services.timer.showDemoRound(.focus(minutes: 90), on: "Kartoffelgratin mit Rosmarin", secondsLeft: 3899)
        services.timer.showDemoOthers(Array(repeating: ("Kartoffelgratin mit Rosmarin", 1439, 86_000), count: TimerModel.limit))
        expectFit(services, .timer)
        services.timer.showDemoOthers([(nil, 1439, 86_000), (nil, 1439, 86_000)], shows: 0)
        expectFit(services, .timer)
        services.timer.add()
        expectFit(services, .timer)
    }

    @Test(arguments: AppearanceOptions.Letters.allCases) func aChargingMacAndACountdownFromAnEventFit(letters: AppearanceOptions.Letters) {
        let services = Screen.demoServices()
        services.preferences.values.appearanceOptions.letters = letters
        services.hardware.showDemo(ChargerDetails(watts: 140, fullAt: Date()), level: 1)
        for hidden in 0...4 {
            services.preferences.values.devicesOptions.hidden = Set(services.devices.devices.prefix(hidden).map(\.id))
            expectFit(services, .devices)
        }
        services.countdown.add(CountdownWish(title: String(repeating: "Betriebsversammlung ", count: 6), day: services.countdown.today.adding(400), isRepeating: true))
        #expect(services.countdown.answer != nil)
        services.preferences.values.pages = [Page(left: .countdown)]
        expectFit(services, .countdown)
        // Without a place of its own it has the whole panel.
        services.preferences.values.pages = [Page(left: .notes)]
        expectFit(services, .countdown, in: [.full])
    }

    @Test func severalAccountsWithLongNamesFit() {
        let services = Screen.demoServices()
        services.agents.showDemoAccounts(["Private account", "Work in Hamburg", "Volunteering"])
        #expect(services.agents.options.sources.count == 4)
        expectFit(services, .agents)
    }

    private func expectFit(_ services: Services, _ activity: ActivityID, in sizes: [ActivitySize] = [.half, .full]) {
        for size in sizes {
            let width = size == .half ? Theme.halfWidth : Theme.fullWidth
            // The script lays its lines out for the tile once it is on screen.
            services.prompter.breakLines(isFull: size == .full)
            let view = services.view(for: activity, size: size), tile = CGSize(width: width, height: Theme.contentHeight)
            let taken = NSHostingController(rootView: view).sizeThatFits(in: tile)
            let height = NSHostingController(rootView: view.fixedSize(horizontal: false, vertical: true)).sizeThatFits(in: tile).height
            #expect(taken.width < width + 0.5, "\(activity) in \(size)")
            #expect(max(taken.height, height) < tile.height + 0.5, "\(activity) in \(size)")
        }
    }

    @Test(arguments: AppearanceOptions.Letters.allCases) func anOpenedEventFitsHalfAPage(letters: AppearanceOptions.Letters) {
        let services = Screen.demoServices()
        services.preferences.values.appearanceOptions.letters = letters
        services.calendar.showDemoEvent()
        let tile = CGSize(width: Theme.halfWidth, height: Theme.contentHeight)
        #expect(NSHostingController(rootView: services.view(for: .calendar, size: .half)).sizeThatFits(in: tile).width < tile.width + 0.5)
    }

    @Test func anEventOpensItsNote() throws {
        let services = Screen.demoServices(), event = try #require(services.calendar.agenda()?.first?.events.first { $0.title == "Design review" })
        services.preferences.values.pages = [Page(left: .calendar, right: nil), Page(left: .notes, right: nil)]
        for _ in 0..<2 {
            services.state.pageIndex = 0
            services.calendar.startNote(for: event, locale: Locale(identifier: "en_GB"))
            #expect(services.currentPage.left == .notes && services.notes.text == "Design review, 11 March 2026\n" && services.notes.notes.count == 4)
        }
    }

    private func said(_ activity: ActivityID, _ size: ActivitySize) -> String {
        AccessibilityTree.read(Screen.demoServices().view(for: activity, size: size), size: CGSize(width: size == .half ? Theme.halfWidth : Theme.fullWidth, height: Theme.contentHeight))
            .flatMap { [$0.label, $0.value] }.joined(separator: "\n")
    }

    @Test func halfAPageOfAgentsLeavesOutAWeekThatIsFine() {
        #expect(said(.agents, .full).contains("Week 62% left"))
        #expect(!said(.agents, .half).contains("Week 62% left"))
        #expect(said(.agents, .half).contains("Resets"))
    }

    @Test func aRunningTimerIsAloneOnItsPage() {
        #expect(!said(.timer, .full).contains("Focus this week"))
    }
}
