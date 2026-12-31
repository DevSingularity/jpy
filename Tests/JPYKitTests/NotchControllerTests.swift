import AppKit
import SwiftUI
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

    @Test func theNotchStaysOutOfItsOwnPicturesAndComesBack() {
        #expect(!controller.isPictured)
        services.capture.loadDemo(reading: nil, phase: .selecting)
        #expect(controller.isPictured)
        // Nobody is there to finish the selection.
        controller.closeWhenNobodyIsThere()
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(!controller.isPictured && services.capture.phase == .idle)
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

    @Test func withNothingToShowTheDrawnIslandTucksAway() throws {
        let laptop = try island(1), monitor = try island(2)
        services.preferences.values.compactOrder = []
        let camera = laptop.panel.frame
        services.preferences.values.tucksAway = true
        controller.placeIslands()
        #expect(services.layout(at: laptop.place).size.height == 32 && laptop.panel.frame == camera, "The camera is there anyway")
        let line = services.layout(at: monitor.place)
        #expect(line.size == CGSize(width: 180, height: NotchLayout.tuckedHeight))
        let top = CGPoint(x: Self.monitor.frame.midX, y: Self.monitor.frame.maxY)
        #expect(controller.isOnClosed(top, of: monitor), "The pointer thrown at the edge finds it")
        #expect(!controller.isOnClosed(CGPoint(x: top.x, y: top.y - 12), of: monitor), "The menu bar under it is free")
        // Anything to say brings it back at its full height, and so does an alert.
        services.timer.startTimer(minutes: 5)
        services.preferences.values.compactOrder = [.timer]
        #expect(services.layout(at: monitor.place).size.height == monitor.place.metrics.height)
        services.preferences.values.compactOrder = []
        services.hud.show(HUDEvent(kind: .power, symbol: "bolt", tint: .white, level: 0.5, text: "50"), for: 60)
        #expect(services.layout(at: monitor.place).size.height == monitor.place.metrics.height)
        controller.show(on: monitor)
        #expect(services.layout(at: monitor.place) == .open(monitor.place.metrics))
        controller.close()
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
        services.hud.show(LimitAlert(source: .claude, reason: .runsOut, remaining: 0.12).event, for: 60)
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

    @Test func escapeIsTakenOnlyWhileAPanelOpenedOnPurposeIsOpen() throws {
        let laptop = try island(1), monitor = try island(2)
        #expect(!controller.takesEscape)
        controller.openShown(on: laptop, onPurpose: false)
        #expect(!controller.takesEscape, "Opened by hover, it stays with the app in front")
        controller.openShown(on: laptop)
        #expect(controller.takesEscape, "Then clicked")
        controller.close()
        #expect(!controller.takesEscape)
        // Every way in, and every way out.
        let ways: [(() -> Void)] = [{ self.controller.open() }, { self.controller.toggle(.quick) }, { self.controller.openShown(on: monitor) }]
        for open in ways {
            let ends: [() -> Void] = [controller.close, controller.escape, { self.controller.fill([1, 2]); self.controller.fill([]) },
                                      { self.desk.displays = []; self.controller.placeIslands(); self.desk.displays = [Self.laptop, Self.monitor]; self.controller.placeIslands() }]
            for end in ends {
                open()
                #expect(controller.takesEscape)
                end()
                #expect(!controller.takesEscape && services.state.phase == .closed)
            }
        }
        controller.dragEntered()
        #expect(!controller.takesEscape, "Dropping something is not reading")
        controller.close()
    }

    @Test func quittingGivesEscapeBack() {
        let app = AppDelegate(isDemo: true, services: services)
        app.notch = controller
        controller.open()
        #expect(controller.takesEscape)
        // Before the wait for a task on its way, which hides the panel and takes up to four seconds.
        _ = app.applicationShouldTerminate(NSApplication.shared)
        #expect(!controller.takesEscape && !controller.isWatching)
        controller.close()
    }

    /// The look after closing over a full screen app came for an island that was gone, and put it on the screen again.
    @Test func anUnpluggedIslandIsLeftAlone() async throws {
        let gone = try island(2)
        controller.fill([2])
        controller.show(on: gone)
        desk.displays.removeLast()
        controller.placeIslands()
        #expect(gone.place.showsOnlyAlerts)
        controller.fill([])
        try await Task.sleep(for: .seconds(Theme.settle + 1))
        #expect(gone.place.showsOnlyAlerts, "Nothing arranges it any more")
    }

    @Test func theVolumeKeysAreLeftToMacOSWhereNoAlertCanShow() throws {
        let hardware = services.hardware
        hardware.canBeSeen = { [controller] in !controller.alertDisplays.isEmpty }
        #expect(hardware.takes(.volumeUp) && hardware.takes(.brightnessDown))
        controller.fill([1])
        #expect(hardware.takes(.mute), "The other display still shows it")
        controller.fill([1, 2])
        #expect(!hardware.takes(.volumeUp) && !hardware.takes(.mute) && !hardware.takes(.brightnessUp))
        controller.fill([2])
        controller.show(on: try island(1))
        #expect(!hardware.takes(.volumeUp), "An open panel shows no alerts")
        controller.close()
        #expect(hardware.takes(.volumeUp))
        services.preferences.values.hudOptions.volume = false
        #expect(!hardware.takes(.volumeUp) && hardware.takes(.brightnessUp))
    }

    @Test func escapeLeavesAnOpenFormBeforeThePanel() throws {
        controller.openShown(on: try island(1))
        services.state.solo = .calendar
        services.calendar.setVisible(true)
        services.calendar.draft = .init(text: "tea")
        controller.escape()
        #expect(services.state.phase == .open && controller.takesEscape)
        controller.escape()
        #expect(services.state.phase == .closed)
        services.calendar.setVisible(false)
    }

    /// SwiftUI draws what leaves a stack at its bottom. Behind the black, the panel was gone before it had shrunk.
    @Test func thePanelIsStillThereWhenItStartsToClose() async throws {
        services.loadDemo()
        services.state.phase = .open
        let size = CGSize(width: 700, height: 240), host = NSHostingView(rootView: NotchRootView(services: services))
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        func lit() throws -> Int {
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            var count = 0
            for x in stride(from: 40, to: bitmap.pixelsWide - 40, by: 6) {
                for y in stride(from: bitmap.pixelsHigh / 4, to: bitmap.pixelsHigh * 3 / 4, by: 6) {
                    if let color = bitmap.colorAt(x: x, y: y), color.alphaComponent > 0.5, color.brightnessComponent > 0.3 { count += 1 }
                }
            }
            return count
        }
        _ = try lit()
        try await Task.sleep(for: .milliseconds(50))
        let open = try lit()
        services.state.phase = .closed
        let closing = try lit()
        #expect(open > 50 && closing > open / 2, "\(closing) of \(open) lit points left")
    }

    @Test func everyPageIsNamedAndFitsBesideTheCamera() throws {
        for activity in ActivityID.allCases { services.preferences.values.add(activity) }
        let pages = services.preferences.values.pages
        #expect(pages.count == PreferenceValues.pageLimit)
        services.state.phase = .open
        for index in pages.indices {
            services.state.pageIndex = index
            let items = AccessibilityTree.read(NotchRootView(services: services), size: CGSize(width: 700, height: 240))
            let tabs = pages.compactMap { page in items.first { $0.label == [page.left, page.right].compactMap { $0?.title }.joined(separator: " and ") } }
            #expect(tabs.count == pages.count && tabs.filter(\.isSelected).count == 1)
            let plus = try #require(items.first { $0.label == "Add from the library" }), panel = (700 - Theme.panelWidth) / 2 - 4000
            #expect(plus.frame.maxX <= panel + (Theme.panelWidth - 180) / 2, "Under the camera at page \(index + 1), \(plus.frame)")
            #expect(zip(tabs, tabs.dropFirst()).allSatisfy { $0.frame.maxX <= $1.frame.minX + 0.5 } && tabs.allSatisfy { $0.frame.width >= 16 })
        }
    }

    @Test func thePanelLeavesTheKeyboardAlone() throws {
        let panel = try island(1).panel
        #expect(panel.becomesKeyOnlyIfNeeded && !panel.isKeyWindow && !panel.isTyping && panel.styleMask.contains(.nonactivatingPanel))
    }
}
