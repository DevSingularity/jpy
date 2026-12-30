import AppKit
import Testing
@testable import JPYKit

/// The controller is never started, so no window reaches the screen.
@MainActor @Suite struct NotchControllerTests {
    private final class Desk { var displays = [laptop, monitor] }

    private static let laptop = NotchDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), housing: CGRect(x: 646, y: 924, width: 179, height: 32))
    private static let monitor = NotchDisplay(id: 2, frame: CGRect(x: 1470, y: -200, width: 2560, height: 1440))

    private let desk = Desk()
    private let services: Services
    private let controller: NotchController

    init() {
        TestWindows.refusesOtherProcesses
        services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.preferences.values.display = .every
        controller = NotchController(services: services, connected: { [desk] in desk.displays }) { _ in }
    }

    private func island(_ id: CGDirectDisplayID) throws -> Island { try #require(controller.islands[id]) }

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

    @Test func changingDisplaysDuringADropKeepsTheDropTarget() throws {
        let laptop = try island(1), monitor = try island(2)
        controller.show(on: laptop)
        defer { controller.close() }
        controller.dragEntered(on: monitor)
        #expect(controller.isOpen(on: monitor))
        #expect(services.state.solo == .shelf && services.state.isDropTarget)
    }

    @Test func onlyOneDisplayOpensAndTheOthersStayClosed() throws {
        let laptop = try island(1), monitor = try island(2)
        #expect(laptop.place.metrics == NotchMetrics(notchWidth: 180, height: 32, hasNotch: true) && !monitor.place.metrics.hasNotch)
        controller.show(on: monitor)
        #expect(controller.isOpen(on: monitor) && !controller.isOpen(on: laptop))
        #expect(services.layout(at: laptop.place).size.height == 32)
        services.state.tall = .clipboard
        controller.show(on: laptop)
        #expect(controller.isOpen(on: laptop) && !controller.isOpen(on: monitor) && services.state.tall == .clipboard)
        controller.close()
        #expect(!controller.isOpen(on: laptop))
    }

    @Test func unpluggingTheDisplayWithThePanelClosesItAndPluggingItInBringsTheIslandBack() throws {
        controller.show(on: try island(2))
        desk.displays.removeLast()
        controller.placeIslands()
        #expect(services.state.phase == .closed && !controller.isWatching && Array(controller.islands.keys) == [1])
        desk.displays.append(Self.monitor)
        controller.placeIslands()
        #expect(controller.islands.count == 2)
        controller.show(on: try island(1))
        desk.displays.removeLast()
        controller.placeIslands()
        #expect(services.state.phase == .open, "The other display does not matter")
        controller.close()
    }

    @Test func noDisplayForAMomentKeepsTheIsland() throws {
        let laptop = try island(1), displays = desk.displays
        controller.show(on: laptop)
        desk.displays = []
        controller.placeIslands()
        #expect(services.state.phase == .closed)
        desk.displays = displays
        controller.recover()
        controller.placeIslands()
        #expect(try island(1) === laptop)
    }

    @Test func aNewResolutionMovesTheWindowAtOnce() throws {
        services.preferences.values.compactOrder = []
        controller.placeIslands()
        // Scaled so the camera strip is left out.
        desk.displays[0] = NotchDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1280, height: 800))
        controller.placeIslands()
        let laptop = try island(1)
        #expect(laptop.panel.frame == CGRect(x: 550, y: 770, width: 180, height: 30))
        #expect(services.state.metrics.hasNotch == false)
    }

    @Test func theDisplayChoiceMovesTheIsland() {
        services.preferences.values.display = .main
        desk.displays.reverse()
        controller.placeIslands()
        #expect(Array(controller.islands.keys) == [2])
        services.preferences.values.display = .notch
        controller.placeIslands()
        #expect(Array(controller.islands.keys) == [1])
    }

    @Test func goingFullscreenClosesThePanelButItCanBeOpenedThereOnPurpose() throws {
        let laptop = try island(1), monitor = try island(2)
        controller.show(on: laptop)
        controller.fill([2])
        #expect(controller.isOpen(on: laptop), "Fullscreen on the other display changes nothing here")
        controller.fill([1, 2])
        #expect(services.state.phase == .closed)
        controller.show(on: monitor)
        controller.fill([2])
        #expect(controller.isOpen(on: monitor))
        controller.close()
    }

    @Test func theWindowCoversTheIslandAndNothingElse() throws {
        services.loadDemo()
        services.preferences.values.compactOrder = [.timer, .calendar]
        controller.placeIslands()
        let laptop = try island(1), layout = services.layout(at: laptop.place)
        #expect(layout.hasBubble && laptop.panel.frame == layout.windowFrame(on: Self.laptop))
        #expect(laptop.panel.frame.minX == layout.islandFrame(on: Self.laptop).minX)
        // The view inside stays centred on the camera.
        let host = try #require(laptop.panel.contentView?.subviews.first)
        #expect(laptop.panel.frame.minX + host.frame.midX == Self.laptop.axis)
    }

    @Test func theIslandOpensOnWhatItShows() throws {
        services.loadDemo()
        let laptop = try island(1)
        func opened(_ order: [ActivityID], onBubble: Bool = false, from page: Int = 2) -> (page: Int, solo: ActivityID?) {
            services.preferences.values.compactOrder = order
            services.state.pageIndex = page
            let frame = services.layout(at: laptop.place).windowFrame(on: Self.laptop)
            controller.openShown(on: laptop, at: CGPoint(x: onBubble ? frame.maxX - 5 : Self.laptop.axis, y: 945))
            defer { controller.close() }
            return (services.state.pageIndex, services.state.solo)
        }
        #expect(opened([.timer, .calendar]) == (1, nil))
        #expect(opened([.timer, .calendar], onBubble: true) == (0, nil))
        #expect(opened([.clocks]) == (2, nil), "Clocks are always there")
        #expect(opened([.timer, .clocks], onBubble: true) == (2, .clocks), "On no page")
        services.preferences.values.pages.removeAll { $0.left == .timer }
        #expect(opened([.timer]) == (2, .timer))
        services.hud.show(LimitAlert(tool: .claude, reason: .runsOut, remaining: 0.12).event, for: 60)
        #expect(services.activityToOpen() == nil)
    }

    @Test func onlyTheClosedIslandItselfTakesClicksWhileThePanelCloses() throws {
        let laptop = try island(1), content = try #require(laptop.panel.contentView)
        controller.show(on: laptop)
        controller.close()
        #expect(laptop.panel.frame.height > 100)
        func hit(_ x: CGFloat, _ y: CGFloat) -> NSView? { content.hitTest(laptop.panel.convertPoint(fromScreen: CGPoint(x: x, y: y))) }
        #expect(hit(Self.laptop.axis, 945) === content && hit(Self.laptop.axis + 60, 800) == nil)
    }

    @Test func aWaitingAgentOpensItsPage() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.present(.agents)
        #expect(services.state.pageIndex == 2 && services.state.solo == nil)
        services.present(.notes)
        #expect(services.state.solo == .notes && services.state.pageIndex == 2)
    }

    @Test func thePanelLeavesTheKeyboardAlone() throws {
        let panel = try island(1).panel
        #expect(panel.becomesKeyOnlyIfNeeded && !panel.isKeyWindow && !panel.isTyping && panel.styleMask.contains(.nonactivatingPanel))
    }
}
