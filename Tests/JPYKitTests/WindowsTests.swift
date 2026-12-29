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
    func requestAccess() { requests += 1 }
    func front(of pid: pid_t, displays: [DisplayArea]) async throws -> FrontWindow { FrontWindow(layout: nil, canRestore: false) }
    func perform(_ action: WindowAction, pid: pid_t, displays: [DisplayArea]) async throws -> FrontWindow {
        if let failure { throw failure }
        performed.append(action)
        return FrontWindow(layout: action, canRestore: true)
    }
}

@MainActor @Suite struct WindowsTests {
    private let control = FakeWindows()

    private func makeModel(front: WindowsModel.Target? = .init(pid: 42, name: "Editor", path: nil)) -> WindowsModel {
        WindowsModel(control: control) { front }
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
