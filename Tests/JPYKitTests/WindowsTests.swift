import AppKit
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

    @Test func besideTheFrontWindowGoesTheOneBehindIt() {
        let displays = [laptop, left], front = ListedWindow(pid: 1, frame: CGRect(x: 40, y: 80, width: 900, height: 700))
        let palette = ListedWindow(pid: 1, frame: CGRect(x: 60, y: 90, width: 180, height: 400)), elsewhere = ListedWindow(pid: 2, frame: left.usable)
        let browser = ListedWindow(pid: 3, frame: CGRect(x: 100, y: 60, width: 1200, height: 800)), second = ListedWindow(pid: 1, frame: CGRect(x: 0, y: 38, width: 700, height: 600))
        #expect(ListedWindow.behind(front, in: [palette, front, elsewhere, browser, second], display: 0, of: displays) == [browser, second])
        #expect(ListedWindow.behind(front, in: [front, front], display: 0, of: displays) == [front], "Two windows in the same place are still two.")
        #expect(ListedWindow.behind(front, in: [front], display: 0, of: displays).isEmpty)
    }

    @Test func sideBySideAgainSwaps() {
        let half = WindowGeometry.place(WindowAction.leftHalf.unitRect!, in: laptop.usable, gap: 8), other = WindowGeometry.place(WindowAction.rightHalf.unitRect!, in: laptop.usable, gap: 8)
        #expect(WindowGeometry.sides(front: laptop.usable, other: half, on: laptop, gap: 8) == (.leftHalf, .rightHalf))
        #expect(WindowGeometry.sides(front: half, other: other, on: laptop, gap: 8) == (.rightHalf, .leftHalf))
        #expect(WindowGeometry.sides(front: other, other: half, on: laptop, gap: 8) == (.leftHalf, .rightHalf))
    }

    @Test func sideBySideSwapsWindowsThatKeepTheirSize() {
        let settings = CGRect(x: 0, y: 38, width: 715, height: 600), wide = CGRect(x: 612, y: 38, width: 900, height: 874)
        #expect(WindowGeometry.sides(front: settings, other: wide, on: laptop) == (.rightHalf, .leftHalf))
        let swapped = CGRect(x: 797, y: 38, width: 715, height: 600), left = CGRect(x: 0, y: 38, width: 900, height: 874)
        #expect(WindowGeometry.sides(front: left, other: swapped, on: laptop) == (.rightHalf, .leftHalf))
        #expect(WindowGeometry.sides(front: laptop.usable, other: wide, on: laptop) == (.leftHalf, .rightHalf), "Fills the display")
        #expect(WindowGeometry.sides(front: CGRect(x: 40, y: 80, width: 600, height: 500), other: wide, on: laptop) == (.leftHalf, .rightHalf), "Never placed")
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

    /// Apps left out while others were chosen.
    var refused: Set<String> = []
    var requested: [String?] = []

    func hasAccess(to app: WindowsModel.Target?) -> Bool { access && app.map { !refused.contains($0.name) } != false }
    func requestAccess(to app: WindowsModel.Target?) { requests += 1; requested.append(app?.name) }
    var gaps: [CGFloat] = []
    var cycled: [Bool] = []

    func front(of pid: pid_t, area: SnapArea) async throws -> FrontWindow {
        gaps.append(area.gap)
        return FrontWindow(layout: nil, canRestore: false)
    }
    func perform(_ action: WindowAction, pid: pid_t, area: SnapArea, cycles: Bool) async throws -> FrontWindow {
        if let failure { throw failure }
        cycled.append(cycles)
        performed.append(action)
        return FrontWindow(layout: action, canRestore: true)
    }
}

@Suite struct WindowsOptionsTests {
    private func decode(_ json: String) -> WindowsOptions { Preferences.decode(Data(json.utf8)).windowsOptions }

    @Test func defaultsTouchNothing() {
        let options = decode("{}")
        #expect(options == WindowsOptions() && options.shortcuts.isEmpty && options.gap == 0)
        #expect(options.grid.map(\.count) == [5, 5, 5])
    }

    @Test func savedOptionsLoad() throws {
        let old = decode(#"{"windowsOptions":{"gap":8,"layouts":["fill","leftHalf"]}}"#)
        #expect(old.gap == 8 && old.layouts == [.fill, .leftHalf] && old.cyclesSizes)
        var values = PreferenceValues()
        values.windowsOptions.shortcuts = [.leftHalf: HotKey(keyCode: 123, modifiers: [.control, .option])]
        values.windowsOptions.cyclesSizes = false
        #expect(Preferences.decode(Preferences.encode(values)) == values)
        values.windowsOptions.shortcuts[.leftHalf] = nil
        #expect(Preferences.decode(Preferences.encode(values)).windowsOptions.shortcuts.isEmpty)
        #expect(decode(#"{"windowsOptions":{"layouts":["gone"]}}"#) == WindowsOptions())
    }

    @Test func optionsThatAreGoneDoNotCostTheRest() {
        let old = decode(#"{"windowsOptions":{"dragsWindows":true,"dragModifier":"command","gap":8,"layouts":["fill","leftHalf"],"cyclesSizes":false},"focusMinutes":40}"#)
        #expect(old.gap == 8 && old.layouts == [.fill, .leftHalf] && !old.cyclesSizes)
        #expect(Preferences.decode(Data(#"{"windowsOptions":{"dragModifier":"gone"},"focusMinutes":40}"#.utf8)).focusMinutes == 40)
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

    private let preferences = Preferences(defaults: nil)
    private let news = NotificationCenter()

    private func makeModel(front: WindowsModel.Target? = .init(pid: 42, name: "Editor", path: nil)) -> WindowsModel {
        WindowsModel(control: control, frontApp: { front }, preferences: preferences,
                     // Its own, because apps come to the front on this Mac while the tests run.
                     news: (news, news))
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

    @Test func looksAgainWhenAnotherAppComesToTheFront() async throws {
        let model = makeModel()
        model.setVisible(true)
        await model.settle()
        #expect(control.gaps.count == 1)
        news.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        try await eventually("looks again") { control.gaps.count == 2 }
        model.setVisible(false)
        news.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        await model.settle()
        #expect(control.gaps.count == 2)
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
        #expect(!model.hasAsked)
        model.requestAccess()
        #expect(control.requests == 1 && model.hasAsked)
    }

    @Test func saysWhichAppWasLeftOut() async {
        control.refused = ["Notes"]
        let model = makeModel(front: .init(pid: 7, name: "Notes"))
        #expect(!model.performShortcut(.fill))
        #expect(control.performed.isEmpty && model.refusedApp?.name == "Notes" && !model.hasAccess && !model.hasAsked)
        model.requestAccess()
        #expect(control.requested == ["Notes"] && model.hasAsked)
        control.refused = []
        #expect(model.performShortcut(.fill))
        await model.settle()
        #expect(control.performed == [.fill] && model.refusedApp == nil)
    }

    /// macOS said yes before, and the app said no.
    @Test func anAppThatRefusesIsNotAMissingWindow() async {
        control.failure = .noAccess
        let model = makeModel(front: .init(pid: 7, name: "Notes"))
        #expect(model.perform(.fill))
        await model.settle()
        #expect(!model.hasAccess && model.refusedApp?.name == "Notes")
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
