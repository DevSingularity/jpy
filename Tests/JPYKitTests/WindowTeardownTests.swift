import AppKit
import Testing
@testable import JPYKit

/// A display can be unplugged at any moment, so windows go away in the middle of opening, closing and layout. A mistake here ends the whole run.
@MainActor @Suite(.serialized) struct WindowTeardownTests {
    private final class Desk { var displays = [laptop, monitor] }
    private final class Last<Value>: @unchecked Sendable {
        var value: Value?
        init(_ value: Value) { self.value = value }
    }

    private nonisolated static let laptop = NotchDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), housing: CGRect(x: 646, y: 924, width: 179, height: 32))
    private nonisolated static let monitor = NotchDisplay(id: 2, frame: CGRect(x: 1470, y: -200, width: 2560, height: 1440))

    private func run(_ seconds: Double) { RunLoop.main.run(until: Date() + seconds) }

    private func notch(_ desk: Desk) -> NotchController {
        TestWindows.refusesOtherProcesses
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values.display = .every
        return NotchController(services: services, connected: { desk.displays }) { _ in }
    }

    /// Lets go of the last reference on another thread while this one goes on with layout.
    private func letGoElsewhere<Value>(of last: Last<Value>) {
        DispatchQueue.global().async { last.value = nil }
        run(0.02)
    }

    @Test func unpluggingWhileOpeningAndClosing() {
        for round in 0..<30 {
            autoreleasepool {
                let desk = Desk(), controller = notch(desk)
                let closes = round.isMultiple(of: 2), gone = controller.islands[2]?.panel
                controller.show(on: controller.islands[2])
                if round.isMultiple(of: 3) { run(0.01) }
                if closes { controller.close() }
                gone?.contentView?.needsLayout = true
                desk.displays.removeLast()
                controller.placeIslands()
                gone?.contentView?.layoutSubtreeIfNeeded()
                #expect(!controller.isWatching && Array(controller.islands.keys) == [1])
            }
            run(0.005)
        }
    }

    @Test func theLastReferenceMayGoOnAnyThread() {
        for round in 0..<40 {
            let last = autoreleasepool {
                let controller = notch(Desk())
                controller.show(on: controller.islands[1])
                if round.isMultiple(of: 2) { run(0.01) }
                controller.close()
                return Last(controller)
            }
            letGoElsewhere(of: last)
        }
    }

    @Test func componentWindowsMayGoOnAnyThread() throws {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        for _ in 0..<40 {
            let last = try autoreleasepool {
                let windows = StandaloneWindows(services: services, defaults: nil, screen: .init(present: { _ in }, areas: { [Self.laptop.frame] }, main: { Self.laptop.frame }))
                windows.show(.timer)
                let window = try #require(windows.open[.timer])
                window.panel.contentView?.needsLayout = true
                windows.close(.timer)
                return Last(window)
            }
            letGoElsewhere(of: last)
        }
    }
}
