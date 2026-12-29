import CoreGraphics
import Foundation
import Testing
@testable import JPYKit

@Suite struct WindowGeometryTests {
    /// 14 inch notch display with a menu bar and a Dock below.
    private let laptop = DisplayArea(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visible: CGRect(x: 0, y: 70, width: 1512, height: 874),
                                     safeTop: 38, mainHeight: 982)
    /// Left of the main display and higher, with its own menu bar.
    private let left = DisplayArea(frame: CGRect(x: -2560, y: 200, width: 2560, height: 1440), visible: CGRect(x: -2560, y: 200, width: 2560, height: 1415),
                                   safeTop: 0, mainHeight: 982)
    private let above = DisplayArea(frame: CGRect(x: 0, y: 982, width: 1920, height: 1080), visible: CGRect(x: 0, y: 982, width: 1920, height: 1055),
                                    safeTop: 0, mainHeight: 982)

    @Test func flipsDisplaysToTheTopLeft() {
        #expect(laptop.usable == CGRect(x: 0, y: 38, width: 1512, height: 874))
        #expect(left.frame == CGRect(x: -2560, y: -658, width: 2560, height: 1440))
        #expect(left.usable == CGRect(x: -2560, y: -633, width: 2560, height: 1415))
        #expect(above.usable == CGRect(x: 0, y: -1055, width: 1920, height: 1055))
    }

    @Test func staysBelowTheNotchWhenTheMenuBarHides() {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(DisplayArea(frame: frame, visible: frame, safeTop: 38, mainHeight: 982).usable == CGRect(x: 0, y: 38, width: 1512, height: 944))
    }

    @Test func aDockOnTheSideMovesTheEdge() {
        let display = DisplayArea(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: CGRect(x: 80, y: 0, width: 1360, height: 875), safeTop: 0, mainHeight: 900)
        #expect(WindowGeometry.frame(for: .leftHalf, window: .zero, on: display) == CGRect(x: 80, y: 25, width: 680, height: 875))
    }

    @Test func layoutsTileWithoutGaps() throws {
        for display in [laptop, left, above, DisplayArea(frame: CGRect(x: 0, y: 0, width: 1367, height: 767), usable: CGRect(x: 0, y: 25, width: 1367, height: 733))] {
            for group: [WindowAction] in [[.leftHalf, .rightHalf], [.topHalf, .bottomHalf], [.leftThird, .centreThird, .rightThird], [.topLeft, .topRight, .bottomLeft, .bottomRight]] {
                let frames = try group.map { try #require(WindowGeometry.frame(for: $0, window: .zero, on: display)) }
                #expect(frames.reduce(0) { $0 + $1.width * $1.height } == display.usable.width * display.usable.height)
                #expect(frames.dropFirst().reduce(frames[0]) { $0.union($1) } == display.usable)
            }
        }
    }

    @Test func gapsAreEvenEverywhere() throws {
        let area = laptop.usable
        for group: [WindowAction] in [[.leftHalf, .rightHalf], [.leftThird, .centreThird, .rightThird], [.leftTwoThirds, .rightThird]] {
            let frames = try group.map { try #require(WindowGeometry.frame(for: $0, window: .zero, on: laptop, gap: 10)) }
            #expect(frames[0].minX == area.minX + 10 && frames.last!.maxX == area.maxX - 10)
            #expect(frames.allSatisfy { $0.minY == area.minY + 10 && $0.maxY == area.maxY - 10 })
            #expect(zip(frames, frames.dropFirst()).allSatisfy { $1.minX - $0.maxX == 10 })
            #expect(frames.map { WindowGeometry.layout(of: $0, on: laptop, gap: 10) } == group)
        }
        let full = try #require(WindowGeometry.frame(for: .fill, window: .zero, on: laptop, gap: 32))
        #expect(WindowGeometry.layout(of: full, on: laptop) == nil)
        #expect(WindowGeometry.move(full, from: laptop, to: above, gap: 32) == above.usable.insetBy(dx: 32, dy: 32))
    }

    @Test func repeatingGoesThroughTheSizes() throws {
        for action: WindowAction in [.leftHalf, .rightHalf, .topHalf, .bottomHalf, .bottomRight] {
            var frames = [CGRect(x: 50, y: 90, width: 500, height: 400)]
            for _ in 0..<4 { frames.append(try #require(WindowGeometry.frame(for: action, window: frames.last!, on: laptop, gap: 8, cycles: true))) }
            let half = try #require(WindowGeometry.frame(for: action, window: .zero, on: laptop, gap: 8))
            #expect(frames[1] == half && frames[4] == half)
            let areas = frames[1...3].map { $0.width * $0.height }
            #expect(areas[1] < areas[0] && areas[0] < areas[2], "\(action)")
            #expect(WindowGeometry.frame(for: action, window: half, on: laptop, gap: 8) == half)
        }
        #expect(WindowGeometry.frame(for: .fill, window: laptop.usable, on: laptop, cycles: true) == laptop.usable)
    }

    @Test func centreKeepsTheSizeUnlessItDoesNotFit() {
        #expect(WindowGeometry.frame(for: .centre, window: CGRect(x: 3, y: 3, width: 800, height: 600), on: laptop) == CGRect(x: 356, y: 175, width: 800, height: 600))
        #expect(WindowGeometry.frame(for: .centre, window: CGRect(x: 0, y: 0, width: 9000, height: 9000), on: laptop) == laptop.usable)
    }

    @Test func findsTheDisplayWithMostOfTheWindow() {
        let displays = [laptop, left, above]
        #expect(WindowGeometry.display(for: CGRect(x: -600, y: 100, width: 800, height: 400), in: displays) == 1)
        #expect(WindowGeometry.display(for: CGRect(x: 100, y: -300, width: 400, height: 200), in: displays) == 2)
        #expect(WindowGeometry.display(for: CGRect(x: 5000, y: 5000, width: 100, height: 100), in: displays) == 0)
        #expect(WindowGeometry.display(for: .zero, in: []) == nil)
    }

    @Test func nextDisplayGoesRound() {
        let displays = [laptop, left, above]
        #expect(WindowGeometry.nextDisplay(after: 1, in: displays) == 2)
        #expect(WindowGeometry.nextDisplay(after: 2, in: displays) == 0)
        #expect(WindowGeometry.nextDisplay(after: 0, in: displays) == 1)
        #expect(WindowGeometry.nextDisplay(after: 0, in: [laptop]) == nil)
    }

    @Test func movingKeepsTheLayoutOrThePlace() {
        #expect(WindowGeometry.move(laptop.usable, from: laptop, to: left) == left.usable)
        let half = WindowGeometry.place(WindowAction.rightHalf.unitRect!, in: laptop.usable)
        #expect(WindowGeometry.move(half, from: laptop, to: above) == CGRect(x: 960, y: -1055, width: 960, height: 1055))
        let corner = CGRect(x: 1112, y: 612, width: 400, height: 300)
        #expect(WindowGeometry.move(corner, from: laptop, to: above) == CGRect(x: 1520, y: -300, width: 400, height: 300))
    }

    @Test func recognisesALayout() {
        #expect(WindowGeometry.layout(of: CGRect(x: 0, y: 38, width: 750, height: 868), on: laptop) == .leftHalf)
        #expect(WindowGeometry.layout(of: CGRect(x: 40, y: 80, width: 750, height: 700), on: laptop) == nil)
    }

    @Test func stubbornWindowsKeepTheirEdge() {
        let right = WindowGeometry.place(WindowAction.rightHalf.unitRect!, in: laptop.usable)
        #expect(WindowGeometry.origin(for: CGSize(width: 900, height: 874), wanted: right, in: laptop.usable) == CGPoint(x: 612, y: 38))
        let bottom = WindowGeometry.place(WindowAction.bottomRight.unitRect!, in: laptop.usable)
        #expect(WindowGeometry.origin(for: CGSize(width: 756, height: 500), wanted: bottom, in: laptop.usable) == CGPoint(x: 756, y: 412))
        #expect(WindowGeometry.origin(for: CGSize(width: 2000, height: 1200), wanted: right, in: laptop.usable) == laptop.usable.origin)
    }

    @Test func restoreRemembersTheFirstFrame() {
        var memory = RestoreMemory<Int>()
        let start = CGRect(x: 10, y: 50, width: 500, height: 400), half = CGRect(x: 0, y: 38, width: 756, height: 874)
        memory.snapped(1, from: start, to: half)
        memory.snapped(1, from: half, to: laptop.usable)
        #expect(memory.original(1) == start)
        let moved = CGRect(x: 90, y: 90, width: 600, height: 500)
        memory.snapped(1, from: moved, to: half)
        #expect(memory.original(1) == moved)
        for key in 2...60 { memory.snapped(key, from: start, to: half) }
        #expect(memory.original(1) == nil && memory.original(60) == start)
    }
}

private final class FakeWindows: WindowControl, @unchecked Sendable {
    var access = true
    var requests = 0
    var performed: [WindowAction] = []
    var failure: WindowFailure?

    func hasAccess() -> Bool { access }
    func confirmsAccess() -> Bool { access }
    func requestAccess() { requests += 1 }
    var gaps: [CGFloat] = []
    var cycled: [Bool] = []

    func front(of pid: pid_t, area: SnapArea) async throws -> FrontWindow {
        gaps.append(area.gap)
        return FrontWindow(layout: nil, canRestore: false)
    }
    func toggleFill(at point: CGPoint, area: SnapArea, claim: @Sendable () -> Bool) async -> Bool { claim() }
    func perform(_ action: WindowAction, pid: pid_t, area: SnapArea, cycles: Bool) async throws -> FrontWindow {
        if let failure { throw failure }
        cycled.append(cycles)
        performed.append(action)
        return FrontWindow(layout: action, canRestore: true)
    }
}

private final class FakeTap: PointerTap, @unchecked Sendable {
    var refuses = false
    private(set) var starts = 0
    private(set) var replayed: [PointerEvent] = []
    private var handle: ((PointerEvent) -> Bool)?
    private var interrupted: (() -> Void)?
    private(set) var isSuspended = false
    var isRunning: Bool { handle != nil }

    func start(handle: @escaping @Sendable (PointerEvent) -> Bool, interrupted: @escaping @Sendable () -> Void) -> Bool {
        starts += 1
        guard !refuses else { return false }
        self.handle = handle
        self.interrupted = interrupted
        return true
    }
    func stop() { handle = nil; interrupted = nil }
    func suspend() { isSuspended = true }
    func resume() { isSuspended = false }
    func replay(_ events: [PointerEvent]) { replayed += events }
    /// True when the app would not see it.
    func send(_ event: PointerEvent) -> Bool { handle?(event) ?? false }
    func interrupt() { isSuspended = true; interrupted?() }
}

private final class FakeGrabber: WindowGrabber, @unchecked Sendable {
    final class Window: GrabbedWindow {
        var frame = CGRect(x: 100, y: 100, width: 600, height: 400)
        var canResize = true
        var isGone = false
        var origins: [CGPoint] = []
        var sizes: [CGSize] = []
        func move(to origin: CGPoint) -> Bool { origins.append(origin); return !isGone }
        func resize(to size: CGSize, keeping corner: WindowCorner, of frame: CGRect) -> Bool { sizes.append(size); return !isGone }
    }
    var window: Window? = Window()
    var lookups = 0
    /// Holds the lookup, as a busy app would.
    var gate: DispatchSemaphore?
    func window(at point: CGPoint) -> (any GrabbedWindow)? {
        lookups += 1
        gate?.wait()
        return window
    }
}

private func event(_ phase: PointerEvent.Phase, _ x: CGFloat, _ y: CGFloat, _ button: PointerEvent.Button = .left,
                   _ flags: CGEventFlags = [.maskControl, .maskAlternate], clicks: Int = 1) -> PointerEvent {
    PointerEvent(phase: phase, button: button, point: CGPoint(x: x, y: y), flags: flags, clicks: clicks)
}

@Suite struct DragDeciderTests {
    @Test func otherCombinationsReachTheApp() {
        var decider = DragDecider(modifier: .controlOption)
        for flags: CGEventFlags in [[], .maskControl, .maskAlternate, .maskCommand, [.maskControl, .maskAlternate, .maskShift], [.maskControl, .maskAlternate, .maskCommand]] {
            for phase: PointerEvent.Phase in [.down, .dragged, .up] {
                let answer = decider.handle(event(phase, 5, 5, .left, flags))
                #expect(!answer.takes && answer.step == nil)
            }
        }
        // Caps lock is not a modifier people hold.
        #expect(decider.handle(event(.down, 5, 5, .left, [.maskControl, .maskAlternate, .maskAlphaShift])).takes)
    }

    @Test func releasingTheKeysMidDragStillEndsIt() {
        var decider = DragDecider(modifier: .command)
        #expect(decider.handle(event(.down, 0, 0, .left, .maskCommand)).step == .begin(id: 1, .move, .zero))
        #expect(decider.handle(event(.dragged, 2, 0, .left, [])) == (true, nil))
        #expect(decider.handle(event(.dragged, 20, 0, .left, [])) == (true, .drag(id: 1, CGPoint(x: 20, y: 0))))
        #expect(decider.handle(event(.down, 20, 0, .right, [])) == (false, nil))
        #expect(decider.handle(event(.up, 25, 0, .left, [])) == (true, .end(id: 1, CGPoint(x: 25, y: 0))))
        #expect(decider.handle(event(.up, 25, 0, .left, [])) == (false, nil))
    }

    @Test func aLostReleaseNeverSticks() {
        var decider = DragDecider(modifier: .controlOption)
        _ = decider.handle(event(.down, 0, 0))
        #expect(decider.handle(event(.down, 0, 0, .left, [])) == (false, nil))
        #expect(decider.handle(event(.dragged, 90, 0, .left, [])) == (false, nil))
        #expect(decider.handle(event(.up, 90, 0, .left, [])) == (false, nil))
        _ = decider.handle(event(.down, 0, 0))
        decider.reset()
        #expect(decider.handle(event(.up, 0, 0)) == (false, nil))
        #expect(decider.fail(2).isEmpty)
    }

    @Test func handsEverythingBackInOrder() {
        var decider = DragDecider(modifier: .controlOption)
        let down = event(.down, 0, 0), up = event(.up, 0, 0)
        _ = decider.handle(down)
        _ = decider.handle(up)
        #expect(decider.fail(1) == [down, up])
        _ = decider.handle(down)
        #expect(decider.fail(2) == [down])
        let drag = event(.dragged, 1, 1)
        #expect(decider.handle(drag) == (true, .giveBack(id: 2, [drag])))
        #expect(decider.handle(up) == (true, .giveBack(id: 2, [up])))
        #expect(decider.handle(up) == (false, nil))
        var replay = down
        replay.isReplay = true
        #expect(decider.handle(replay) == (false, nil))
    }

    @Test func everySecondClickFills() {
        var decider = DragDecider(modifier: .controlOption)
        var gestures: [DragDecider.Gesture] = []
        for clicks in 1...4 {
            if case .begin(_, let gesture, _) = decider.handle(event(.down, 0, 0, clicks: clicks)).step { gestures.append(gesture) }
            _ = decider.handle(event(.up, 0, 0, clicks: clicks))
        }
        #expect(gestures == [.move, .fill, .move, .fill])
    }

    @Test func resizingKeepsTheOppositeCorner() {
        let frame = CGRect(x: 100, y: 100, width: 600, height: 400), offset = CGSize(width: 50, height: 30)
        #expect(WindowCorner.nearest(to: CGPoint(x: 110, y: 480), in: frame) == .bottomLeft)
        #expect(WindowCorner.nearest(to: CGPoint(x: 690, y: 110), in: frame) == .topRight)
        for (corner, size, fixed) in [(WindowCorner.topLeft, CGSize(width: 550, height: 370), CGPoint(x: 700, y: 500)), (.topRight, CGSize(width: 650, height: 370), CGPoint(x: 100, y: 500)),
                                      (.bottomLeft, CGSize(width: 550, height: 430), CGPoint(x: 700, y: 100)), (.bottomRight, CGSize(width: 650, height: 430), CGPoint(x: 100, y: 100))] {
            #expect(corner.size(of: frame, movedBy: offset) == size)
            for size in [size, CGSize(width: 580, height: 390)] {
                let result = CGRect(origin: corner.origin(for: size, resizing: frame), size: size)
                #expect([result.minX, result.maxX].contains(fixed.x) && [result.minY, result.maxY].contains(fixed.y))
            }
        }
        #expect(WindowCorner.bottomRight.size(of: frame, movedBy: CGSize(width: -9999, height: -9999)) == WindowCorner.minimum)
        #expect(WindowCorner.bottomRight.size(of: CGRect(x: 0, y: 0, width: 60, height: 40), movedBy: .zero) == CGSize(width: 60, height: 40))
    }
}

@MainActor @Suite struct WindowDragTests {
    private let tap = FakeTap(), grabber = FakeGrabber()
    private let drag: WindowDrag
    private var window: FakeGrabber.Window { grabber.window! }

    init() { drag = WindowDrag(tap: tap, windows: grabber, mac: Self.still) }
    private static let still = WindowDrag.Mac(isEscapeDown: { false }, interval: nil, patience: nil)

    private func start(access: Bool = true, fills: Bool = true, lost: @escaping @Sendable () -> Void = {}) {
        #expect(drag.start(modifier: .controlOption, actions: .init(hasAccess: { access }, confirmsAccess: { access }, toggleFill: { _, claim in claim() && fills }, lostAccess: lost, gaveUp: { _ in })))
    }

    @Test func writesOnlyTheLatestPosition() {
        start()
        grabber.gate = DispatchSemaphore(value: 0)
        #expect(tap.send(event(.down, 200, 200)))
        for x in 1...100 { #expect(tap.send(event(.dragged, 200 + CGFloat(x), 200))) }
        #expect(tap.send(event(.up, 310, 220)))
        grabber.gate?.signal()
        drag.settle()
        #expect(window.origins == [CGPoint(x: 210, y: 120)] && grabber.lookups == 1 && tap.replayed.isEmpty)
    }

    @Test func aStillClickMovesNothing() {
        start()
        _ = tap.send(event(.down, 200, 200))
        _ = tap.send(event(.dragged, 201, 201))
        _ = tap.send(event(.up, 201, 201))
        drag.settle()
        #expect(window.origins.isEmpty)
    }

    @Test func rightDragResizes() {
        start()
        _ = tap.send(event(.down, 690, 490, .right))
        _ = tap.send(event(.up, 740, 520, .right))
        drag.settle()
        #expect(window.sizes == [CGSize(width: 650, height: 430)] && window.origins.isEmpty)
    }

    @Test func clicksComeBackWhenThereIsNoWindow() {
        grabber.window = nil
        start()
        let down = event(.down, 1, 1), up = event(.up, 1, 1)
        #expect(tap.send(down))
        drag.settle()
        #expect(tap.replayed == [down])
        #expect(tap.send(up))
        #expect(tap.replayed == [down, up])
        #expect(!tap.send(event(.down, 1, 1, .left, [])))
    }

    @Test func aFixedWindowKeepsItsRightClick() {
        window.canResize = false
        start()
        let down = event(.down, 200, 200, .right), up = event(.up, 200, 200, .right)
        _ = tap.send(down)
        _ = tap.send(up)
        drag.settle()
        #expect(tap.replayed == [down, up])
    }

    @Test func clicksComeBackWithoutAccess() async throws {
        let lost = Flag()
        start(access: false) { lost.raise() }
        let down = event(.down, 200, 200)
        _ = tap.send(down)
        drag.settle()
        #expect(tap.replayed == [down] && grabber.lookups == 0 && lost.isRaised)
    }

    @Test func goesOnAfterMacOSTurnsItOff() {
        start()
        _ = tap.send(event(.down, 200, 200))
        tap.interrupt()
        #expect(!tap.send(event(.up, 300, 300)))
        #expect(tap.send(event(.down, 200, 200)))
        _ = tap.send(event(.up, 220, 200))
        drag.settle()
        #expect(window.origins == [CGPoint(x: 120, y: 100)])
    }

    @Test func stopsWritingWhenTheWindowIsGone() {
        window.isGone = true
        start()
        _ = tap.send(event(.down, 200, 200))
        for x in [250, 300, 350] { _ = tap.send(event(.dragged, CGFloat(x), 200)); drag.settle() }
        #expect(window.origins.count == 1)
    }

    @Test func doubleClickFillsOrComesBack() async throws {
        start(fills: false)
        let down = event(.down, 200, 200, clicks: 2), up = event(.up, 200, 200, clicks: 2)
        #expect(tap.send(down))
        #expect(tap.send(up))
        try await eventually("handed back") { tap.replayed == [down, up] }
        drag.stop()
        #expect(!tap.isRunning)
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func raise() { lock.withLock { value = true } }
    var isRaised: Bool { lock.withLock { value } }
}

@Suite struct WindowsOptionsTests {
    private func decode(_ json: String) -> WindowsOptions { Preferences.decode(Data(json.utf8)).windowsOptions }

    @Test func defaultsTouchNothing() {
        let options = decode("{}")
        #expect(options == WindowsOptions() && !options.dragsWindows && options.shortcuts.isEmpty && options.gap == 0)
        #expect(options.grid.map(\.count) == [5, 5, 5])
    }

    @Test func savedOptionsLoad() throws {
        let old = decode(#"{"windowsOptions":{"gap":8,"layouts":["fill","leftHalf"]}}"#)
        #expect(old.gap == 8 && old.layouts == [.fill, .leftHalf] && old.cyclesSizes && old.dragModifier == .controlOption)
        var values = PreferenceValues()
        values.windowsOptions.shortcuts = [.leftHalf: HotKey(keyCode: 123, modifiers: [.control, .option])]
        values.windowsOptions.dragModifier = .option
        #expect(Preferences.decode(Preferences.encode(values)) == values)
        values.windowsOptions.shortcuts[.leftHalf] = nil
        #expect(Preferences.decode(Preferences.encode(values)).windowsOptions.shortcuts.isEmpty)
        #expect(decode(#"{"windowsOptions":{"layouts":["gone"]}}"#) == WindowsOptions())
    }

    @Test func theGridHasNoHolesForAnyCount() {
        for count in 1...WindowAction.allCases.count {
            var options = WindowsOptions()
            options.layouts = Array(WindowAction.allCases.prefix(count))
            let grid = options.grid
            #expect(grid.flatMap { $0 } == Array(options.layouts.prefix(15)) && grid.count <= 3)
            for size: ActivitySize in [.half, .full] {
                let cells = grid.indices.map { LayoutCell(row: $0, rows: grid.count, columns: grid[0].count, size: size, aspect: 1.8) }
                for cell in cells {
                    #expect(cell.size.height >= 24 && cell.size.width >= 48)
                    #expect(cell.diagram.height >= 14 && cell.diagram.width <= cell.size.width && cell.diagram.height <= cell.size.height)
                }
                if size == .half, grid.count == 3 {
                    #expect(cells.map(\.size.height) == [42, 24, 24] && cells.map(\.diagram.height) == [30, 14, 14])
                }
            }
        }
        var empty = WindowsOptions()
        empty.layouts = []
        #expect(empty.grid.count == 3)
    }

    @Test func oneLayoutAlwaysStays() {
        var options = WindowsOptions()
        options.show(.leftTwoThirds)
        #expect(options.layouts.count == 15)
        WindowAction.allCases.forEach { options.hide($0) }
        #expect(options.layouts.count == 1)
        options.show(.leftTwoThirds)
        options.layouts.shift(.leftTwoThirds, by: -1)
        #expect(options.layouts.first == .leftTwoThirds)
        options.layouts.shift(.leftTwoThirds, by: -1)
        #expect(options.layouts.first == .leftTwoThirds)
    }
}

@MainActor @Suite struct WindowsTests {
    private let control = FakeWindows()

    private let tap = FakeTap()
    private let preferences = Preferences(defaults: nil)

    private func makeModel(front: WindowsModel.Target? = .init(pid: 42, name: "Editor", path: nil)) -> WindowsModel {
        WindowsModel(control: control, frontApp: { front }, preferences: preferences, drag: WindowDrag(tap: tap, windows: FakeGrabber(), mac: .init(isEscapeDown: { false }, interval: nil, patience: nil)))
    }

    @Test func theTapRunsOnlyWhenEverythingAllowsIt() async throws {
        let model = makeModel()
        model.start()
        #expect(tap.starts == 0 && model.dragStatus == .off)
        preferences.values.windowsOptions.dragsWindows = true
        try await eventually("unused stays off") { model.dragStatus == .off }
        #expect(tap.starts == 0)
        preferences.values.pinned.append(.windows)
        try await eventually("starts") { tap.isRunning && model.dragStatus == .on }
        preferences.values.windowsOptions.dragModifier = .command
        preferences.values.remove(.windows)
        try await eventually("stops with the component") { !tap.isRunning }
        preferences.values.add(.windows)
        try await eventually("starts again") { tap.isRunning }
        preferences.values.windowsOptions.dragsWindows = false
        try await eventually("stops with the option") { !tap.isRunning }
        preferences.values.windowsOptions.dragsWindows = true
        try await eventually("on once more") { tap.isRunning }
        model.stop()
        #expect(!tap.isRunning && model.dragStatus == .off)
    }

    @Test func theTapLetsGoWhenAccessChanges() async throws {
        preferences.values.pinned.append(.windows)
        preferences.values.windowsOptions.dragsWindows = true
        let model = makeModel()
        model.start()
        #expect(tap.isRunning)
        control.access = false
        model.accessMayHaveChanged()
        #expect(!tap.isRunning)
        try await eventually("says so") { model.dragStatus == .needsAccess }
        control.access = true
        model.accessMayHaveChanged()
        try await eventually("returns") { tap.isRunning && model.dragStatus == .on }
        control.access = false
        tap.interrupt()
        try await eventually("stops") { !tap.isRunning }
        #expect(control.requests == 0)
        model.stop()
    }

    @Test func saysWhenMacOSRefusesTheTap() {
        tap.refuses = true
        preferences.values.pinned.append(.windows)
        preferences.values.windowsOptions.dragsWindows = true
        let model = makeModel()
        model.start()
        #expect(model.dragStatus == .refused)
        model.stop()
    }

    @Test func onlyShortcutsCycleAndTheGapIsUsed() async {
        preferences.values.windowsOptions.gap = 12
        let model = makeModel()
        model.setVisible(true)
        model.perform(.leftHalf)
        model.performShortcut(.leftHalf)
        await model.settle()
        preferences.values.windowsOptions.cyclesSizes = false
        model.performShortcut(.leftHalf)
        await model.settle()
        model.setVisible(false)
        #expect(control.cycled == [false, true, false] && control.gaps == [12])
    }

    @Test func movesAndReportsTheLayout() async {
        let model = makeModel()
        #expect(model.perform(.leftHalf))
        await model.settle()
        #expect(control.performed == [.leftHalf] && model.front?.layout == .leftHalf && model.isAvailable(.restore))
    }

    @Test func neverAsksForAccessOnItsOwn() async {
        control.access = false
        let model = makeModel()
        model.setVisible(true)
        #expect(!model.perform(.fill))
        await model.settle()
        model.setVisible(false)
        #expect(control.requests == 0 && control.performed.isEmpty && !model.hasAccess)
        model.requestAccess()
        #expect(control.requests == 1)
    }

    @Test func saysWhyAWindowStayed() async {
        control.failure = .fullScreen
        let model = makeModel()
        model.perform(.fill)
        await model.settle()
        #expect(model.failure == .fullScreen)
        let empty = makeModel(front: nil)
        empty.setVisible(true)
        #expect(empty.failure == .noWindow && !empty.isAvailable(.fill))
        empty.setVisible(false)
    }

    @Test func demoMovesNothing() async {
        let model = makeModel()
        model.loadDemo()
        model.perform(.fill)
        model.requestAccess()
        await model.settle()
        #expect(control.performed.isEmpty && control.requests == 0)
    }
}
