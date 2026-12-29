import AppKit
import Testing
@testable import JPYKit

/// The controller is never started, so no window reaches the screen.
@MainActor @Suite struct NotchControllerTests {
    private let services: Services
    private let controller: NotchController

    init() {
        services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        controller = NotchController(services: services) { _ in }
    }

    @Test func nothingFollowsThePointerOnceClosed() {
        #expect(!controller.isWatching)
        for _ in 0..<5 {
            controller.open()
            #expect(controller.isWatching)
            controller.open()
            controller.close()
            #expect(!controller.isWatching)
        }
        controller.toggle(.quick)
        controller.toggle(.quick)
        #expect(!controller.isWatching && services.state.phase == .closed)
    }

    /// Wakes in the same step, so clipboard watchers in other tests never notice.
    @Test func theDisplayGoingOffClosesThePanel() {
        controller.closeWhenNobodyIsThere()
        controller.open()
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(services.state.phase == .closed && !controller.isWatching)
    }

    @Test func draggingOverSearchShowsTheShelf() {
        controller.toggle(.quick)
        controller.dragEntered()
        #expect(services.state.tall == nil && services.state.solo == .shelf)
        controller.close()
    }

    @Test func aPointerLeftBesideTheIslandIsCheckedOnceASecond() {
        var pace = HoverPace()
        let rest = CGPoint(x: 10, y: 10)
        for _ in 0..<30 { #expect(pace.wait(at: rest) == .milliseconds(60)) }
        #expect(pace.wait(at: rest) == .milliseconds(250))
        #expect(pace.wait(at: CGPoint(x: 11, y: 10)) == .milliseconds(60))
    }
}
