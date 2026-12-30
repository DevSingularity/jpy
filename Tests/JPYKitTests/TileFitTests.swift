import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// A component that needs more room than its tile pushes it over the edge, and out of line with its neighbour.
@MainActor @Suite struct TileFitTests {
    @Test(arguments: ActivityID.allCases, AppearanceOptions.Letters.allCases) func everyComponentFitsItsTile(activity: ActivityID, letters: AppearanceOptions.Letters) {
        let services = Screen.demoServices()
        services.preferences.values.appearanceOptions.letters = letters
        for (size, width) in [(ActivitySize.half, Theme.halfWidth), (.full, Theme.fullWidth)] {
            // The script lays its lines out for the tile once it is on screen.
            services.prompter.use(width: PrompterOptions.ColumnWidth.medium.points(isFull: size == .full), fontSize: PrompterOptions.TextSize.medium.points(isFull: size == .full))
            let view = services.view(for: activity, size: size), tile = CGSize(width: width, height: Theme.contentHeight)
            let taken = NSHostingController(rootView: view).sizeThatFits(in: tile)
            let height = NSHostingController(rootView: view.fixedSize(horizontal: false, vertical: true)).sizeThatFits(in: tile).height
            #expect(taken.width < width + 0.5, "\(activity) in \(size)")
            #expect(max(taken.height, height) < tile.height + 0.5, "\(activity) in \(size)")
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
