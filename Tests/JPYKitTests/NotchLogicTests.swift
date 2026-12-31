import AppKit
import Testing
@testable import JPYKit

private let laptop = NotchDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), housing: CGRect(x: 646, y: 924, width: 179, height: 32))
private let monitor = NotchDisplay(id: 2, frame: CGRect(x: 1470, y: -200, width: 2560, height: 1440))

@Test func everyComponentHasAnOutlineForTheHeader() {
    for activity in ActivityID.allCases {
        #expect(NSImage(systemSymbolName: activity.outline, accessibilityDescription: nil) != nil, "\(activity.outline)")
    }
}

@Suite struct NotchDisplayTests {
    @Test func choicePicksDisplays() {
        #expect([monitor, laptop].showing(.main) == [monitor])
        #expect([monitor, laptop].showing(.notch) == [laptop])
        #expect([monitor].showing(.notch) == [monitor], "Lid closed, so the drawn island takes over")
        #expect([monitor, laptop].showing(.every) == [monitor, laptop])
        #expect([NotchDisplay]().showing(.notch).isEmpty)
        var mirror = monitor
        mirror.id = 9
        #expect([monitor, mirror, laptop].showing(.every) == [monitor, laptop])
    }

    @Test func pointerOnAnEdgeStillFindsItsDisplay() {
        let displays = [laptop, monitor]
        #expect(displays.under(CGPoint(x: 700, y: 956)) == laptop)
        #expect(displays.under(CGPoint(x: 1470, y: 500)) == monitor)
        #expect(displays.under(CGPoint(x: 2000, y: 1240)) == monitor)
        #expect(displays.under(CGPoint(x: -50, y: 0)) == nil)
    }

    @Test func islandCoversTheCameraAndHangsFromTheTop() {
        var values = PreferenceValues()
        let idle = NotchLayout.closed(laptop.metrics(values), items: [], hud: nil).windowFrame(on: laptop)
        #expect(idle.minX <= 646 && idle.maxX >= 825 && idle.maxY == 956)
        values.notchHeightAdjustment = -40
        #expect(laptop.metrics(values).height == 20)
        values.flatHeight = 24
        #expect(monitor.metrics(values) == NotchMetrics(notchWidth: 180, height: 24, hasNotch: false))
        #expect(NotchLayout.open(monitor.metrics(values)).windowFrame(on: monitor).midX == monitor.frame.midX)
    }

    /// Every width and height a camera housing can report, in half points, on the displays of the MacBooks that have one and at their other resolutions.
    @Test(arguments: [(1470, 956), (1512, 982), (1710, 1107), (1728, 1117), (1280, 832), (1352, 878), (1800, 1169), (2056, 1329), (1024, 666)])
    func theClosedIslandLiesOnTheCameraOfEveryMacBook(width: Int, height: Int) {
        for half in 200...560 {
            for shift in [-1, -0.5, 0, 0.5] {
                for tall in [22, 24, 28, 32, 32.5, 37, 38, 44] {
                    let camera = CGRect(x: (Double(width) - Double(half) / 2) / 2 + shift, y: Double(height) - tall, width: Double(half) / 2, height: tall)
                    let display = NotchDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: width, height: height), housing: camera)
                    let island = NotchLayout.closed(display.metrics(PreferenceValues()), items: [], hud: nil).windowFrame(on: display)
                    guard island.minX <= camera.minX, island.maxX >= camera.maxX, island.minY == camera.minY, island.maxY == camera.maxY,
                          island.width - camera.width <= 3, island.minX == island.minX.rounded(), island.width == island.width.rounded() else {
                        Issue.record("\(island) on \(camera)")
                        return
                    }
                }
            }
        }
    }

    @Test func oldAndUnknownDisplayChoicesLoad() {
        let old = Preferences.decode(Data(#"{"display":"main","flatHeight":26}"#.utf8))
        #expect(old.display == .main && old.flatHeight == 26 && !old.keepsRightSideFree)
        let every = Preferences.decode(Data(#"{"display":"every","keepsRightSideFree":true}"#.utf8))
        #expect(every.display == .every && every.keepsRightSideFree)
        let unknown = Preferences.decode(Data(#"{"display":"wall","flatHeight":26}"#.utf8))
        #expect(unknown.display == .notch && unknown.flatHeight == 26)
    }
}

@Suite struct NotchClosedLayoutTests {
    private let item = CompactItem(activity: .calendar, symbol: "calendar", tint: .red, text: "in 1m", leading: "Quarterly planning with")

    @Test func rightSideStaysFreeWhenAsked() {
        let layout = NotchLayout.closed(.sample, items: [item, item], hud: nil, isOneSided: true)
        let frame = layout.windowFrame(on: laptop), camera = NotchLayout.closed(.sample, items: [], hud: nil).windowFrame(on: laptop)
        #expect(!layout.hasBubble && frame.maxX <= camera.maxX + 6 && frame.minX < camera.minX - 40)
        #expect(frame.width < NotchLayout.closed(.sample, items: [item, item], hud: nil).windowSize.width)
    }

    @Test(arguments: [false, true]) func joinSitsInsideTheIslandClearOfTheCamera(isOneSided: Bool) throws {
        let layout = NotchLayout.closed(.sample, items: [item], hud: nil, isOneSided: isOneSided, hasJoin: true)
        let join = try #require(layout.joinFrame(on: laptop)), camera = try #require(laptop.housing)
        #expect(layout.islandFrame(on: laptop).contains(join) && !join.intersects(camera) && join.height == layout.size.height)
        #expect(NotchLayout.closed(.sample, items: [item], hud: nil).joinFrame(on: laptop) == nil)
    }

    @MainActor @Test func joinShowsOnlyWhileTheCallIsBesideTheCamera() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        #expect(services.offer(in: services.compactItems) == nil && !services.layout().hasJoin)
        #expect(services.offer(in: [item]) == nil, "Nothing starts within a minute")
        services.calendar.showDemoCall(minutesLate: 9)
        #expect(services.offer(in: [item])?.title == "Join")
        services.calendar.showDemoCall(minutesLate: 0)
        #expect(services.offer(in: [item]) == nil, "Fourteen minutes late")
    }

    /// It can wait for hours, and then nobody would see Join or Break.
    @MainActor @Test func aWaitingSessionLeavesTheFrontToACallAndTheEndOfATimer() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values.compactOrder = [.agents, .calendar, .timer]
        services.agents.showDemoWaiting()
        #expect(services.compactItems.map(\.activity) == [.agents, .calendar, .timer], "Before a countdown and the next event")
        services.timer.showDemoEnd(of: .focus(minutes: 25))
        #expect(services.compactItems.prefix(2).map(\.activity) == [.timer, .agents] && services.offer(in: services.compactItems)?.title == "Break")
        services.calendar.showDemoCall(minutesLate: 0)
        #expect(services.compactItems.map(\.activity) == [.calendar, .timer, .agents] && services.offer(in: services.compactItems)?.title == "Join")
    }

    @MainActor @Test func aBreakOrTheNextRoundIsOneClickAway() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values.compactOrder = [.timer]
        #expect(services.offer(in: services.compactItems) == nil)
        services.timer.showDemoEnd(of: .focus(minutes: 25))
        #expect(services.layout().hasJoin && services.offer(in: services.compactItems)?.title == "Break")
        services.offer(in: services.compactItems)?.action()
        #expect(services.timer.countdown.session == .rest(minutes: 5) && !services.layout().hasJoin)
        services.timer.showDemoEnd(of: .rest(minutes: 5))
        services.offer(in: services.compactItems)?.action()
        #expect(services.timer.countdown.session == .focus(minutes: 25) && services.timer.countdown.isRunning)
    }

    @MainActor @Test func aPlaceIsOpenOnlyOnItsOwnDisplay() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        let here = IslandPlace(display: 1, metrics: .sample), there = IslandPlace(display: 2, metrics: .sample)
        services.state.phase = .open
        services.state.openDisplay = 1
        #expect(services.isOpen(at: here) && !services.isOpen(at: there) && services.isOpen(at: nil))
    }
}

@Suite struct NotchHoverTests {
    private let delay = 0.12

    @Test func restingOpensAfterTheDelayAndMovingWithinDoesNotRestartIt() {
        var hover = HoverIntent()
        #expect(hover.move(to: CGPoint(x: 700, y: 930), at: 10, isInside: true, isDragging: false, delay: delay) == 10 + delay)
        #expect(hover.move(to: CGPoint(x: 702, y: 950), at: 10.05, isInside: true, isDragging: false, delay: delay) == 10 + delay)
    }

    @Test func aPointerThatRestedBesideTheIslandIsNotHeldBack() {
        var hover = HoverIntent()
        #expect(hover.move(to: CGPoint(x: 600, y: 900), at: 1, isInside: false, isDragging: false, delay: delay) == nil)
        #expect(hover.move(to: CGPoint(x: 646, y: 930), at: 60, isInside: true, isDragging: false, delay: delay) == 60 + delay)
    }

    @Test func passingAlongTheMenuBarKeepsWaiting() {
        var hover = HoverIntent(), deadline: TimeInterval?
        for step in 0..<12 {
            let time = Double(step) * 0.02
            if let deadline { #expect(deadline > time) }
            deadline = hover.move(to: CGPoint(x: 640 + Double(step) * 16, y: 945), at: time, isInside: true, isDragging: false, delay: delay)
        }
        #expect(deadline == 0.22 + delay)
    }

    @Test func comingUpFastFromBelowCountsAsReaching() {
        var hover = HoverIntent()
        _ = hover.move(to: CGPoint(x: 700, y: 925), at: 0, isInside: true, isDragging: false, delay: delay)
        #expect(hover.move(to: CGPoint(x: 705, y: 955), at: 0.01, isInside: true, isDragging: false, delay: delay) == delay)
    }

    @Test func draggingAWindowAcrossOpensNothingUntilThePointerHasLeft() {
        var hover = HoverIntent()
        let point = CGPoint(x: 700, y: 950)
        #expect(hover.move(to: point, at: 0, isInside: true, isDragging: true, delay: delay) == nil)
        #expect(hover.move(to: point, at: 3, isInside: true, isDragging: false, delay: delay) == nil, "Dropped here")
        hover.leave()
        #expect(hover.move(to: point, at: 4, isInside: true, isDragging: false, delay: delay) == 4 + delay)
        hover.block()
        #expect(hover.move(to: point, at: 5, isInside: true, isDragging: false, delay: delay) == nil, "Closed with Escape")
        #expect(hover.move(to: .zero, at: 6, isInside: false, isDragging: false, delay: delay) == nil)
        #expect(hover.move(to: point, at: 7, isInside: true, isDragging: false, delay: delay) != nil)
    }

    @Test func forgottenHoldsDoNotKeepThePanelOpen() {
        var count = HoldCount()
        count.open(with: 1)
        var isHeld = count.isHeld(1)
        #expect(!isHeld)
        isHeld = count.isHeld(2)
        #expect(isHeld)
        isHeld = count.isHeld(0)
        #expect(!isHeld)
        isHeld = count.isHeld(1)
        #expect(isHeld)
    }
}

@Suite struct NotchFullscreenTests {
    private let film = ScreenWindow(id: 7, pid: 70, frame: monitor.frame)
    private let editor = ScreenWindow(id: 8, pid: 80, frame: CGRect(x: 0, y: 0, width: 1470, height: 923))

    @Test func onlyAnAppThatHidesTheMenuBarFillsADisplay() {
        var judge = FullscreenJudge()
        judge.update(displays: [laptop, monitor], windows: [film, editor], front: 70, frontHidesMenuBar: false)
        #expect(judge.filled.isEmpty, "A large window with a menu bar that hides by itself")
        judge.update(displays: [laptop, monitor], windows: [film, editor], front: 70, frontHidesMenuBar: true)
        #expect(judge.filled == [2: 7])
        judge.update(displays: [laptop, monitor], windows: [film, editor], front: 80, frontHidesMenuBar: false)
        #expect(judge.filled == [2: 7], "The film keeps playing while someone types on the laptop")
        judge.update(displays: [laptop, monitor], windows: [film, editor], front: 70, frontHidesMenuBar: false)
        #expect(judge.filled.isEmpty, "Left fullscreen with the window still large")
    }

    @Test func backAsSoonAsTheWindowIsGone() {
        var judge = FullscreenJudge()
        judge.update(displays: [laptop, monitor], windows: [film], front: 70, frontHidesMenuBar: true)
        judge.update(displays: [laptop, monitor], windows: [], front: 80, frontHidesMenuBar: false)
        #expect(judge.filled.isEmpty)
    }

    @Test func fillingReachesTheCameraAndSplitViewCounts() {
        #expect(FullscreenJudge.fills(CGRect(x: 0, y: 0, width: 1470, height: 924), laptop))
        #expect(FullscreenJudge.fills(CGRect(x: 0, y: 0, width: 730, height: 924), laptop))
        #expect(!FullscreenJudge.fills(editor.frame, laptop), "Ends under the menu bar")
        #expect(!FullscreenJudge.fills(monitor.frame, laptop))
    }
}
