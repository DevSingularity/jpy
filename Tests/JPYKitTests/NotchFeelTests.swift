import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// The small things around opening and closing. The controller is never started, so no window reaches the screen.
@MainActor @Suite struct NotchFeelTests {
    @MainActor private final class Hand {
        var point = CGPoint(x: 700, y: 300), isPressed = false, taps = 0
    }

    private static let laptop = NotchDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), housing: CGRect(x: 646, y: 924, width: 179, height: 32))
    private static let monitor = NotchDisplay(id: 2, frame: CGRect(x: 1470, y: -200, width: 2560, height: 1440))
    private static let camera = CGPoint(x: laptop.axis, y: 955)

    private let hand = Hand()
    private let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
    private let controller: NotchController

    init() {
        services.preferences.values.display = .every
        services.preferences.values.hoverDelay = 0
        controller = NotchController(services: services, connected: { [Self.laptop, Self.monitor] },
                                     pointer: Pointer(location: { [hand] in hand.point }, isPressed: { [hand] in hand.isPressed }, hasJustDropped: { false }),
                                     feel: { [hand] in hand.taps += 1 }) { _ in }
    }

    private func laptop() throws -> Island { try #require(controller.islands[1]) }

    // MARK: Leaving

    @Test func cuttingACornerKeepsThePanelAndLeavingClosesIt() throws {
        hand.point = Self.camera
        controller.show(on: try laptop())
        controller.watchPointer()
        for _ in 0..<3 {
            hand.point = CGPoint(x: 100, y: 500)
            controller.watchPointer()
            #expect(services.state.phase == .open, "Only once outside")
            hand.point = Self.camera
            controller.watchPointer()
        }
        hand.point = CGPoint(x: 100, y: 500)
        controller.watchPointer()
        controller.watchPointer()
        #expect(services.state.phase == .closed)
    }

    @Test func aHeldPanelGivesTheSameTimeOnceItIsFree() {
        var leaving = Leaving()
        #expect((0..<9).allSatisfy { _ in !leaving.look(isInside: false, mayClose: true) }, "Opened by a shortcut, the pointer was never there")
        _ = leaving.look(isInside: true, mayClose: true)
        #expect((0..<9).allSatisfy { _ in !leaving.look(isInside: false, mayClose: false) })
        let looks = (0..<2).map { _ in leaving.look(isInside: false, mayClose: true) }
        #expect(looks == [false, true])
    }

    // MARK: Trackpad

    @Test func theTrackpadTapsWhereAFingerRestsAndNotOnAClick() async throws {
        hand.point = Self.camera
        controller.pointerMoved(on: try laptop())
        try await eventually("opened by hover") { services.state.phase == .open }
        #expect(hand.taps == 1)
        controller.close()
        controller.openShown(on: try laptop(), at: Self.camera)
        controller.close()
        controller.open()
        #expect(hand.taps == 1, "A click, a shortcut and the menu are felt already")
        controller.dragEntered(on: try laptop())
        #expect(hand.taps == 1, "It was open")
        controller.close()
        controller.dragEntered(on: try laptop())
        controller.dragEntered(on: try laptop())
        #expect(hand.taps == 2)
        controller.close()
        services.preferences.values.tapsTrackpad = false
        controller.dragEntered(on: try laptop())
        #expect(hand.taps == 2)
        controller.close()
    }

    // MARK: Swiping up

    @Test func swipingUpFiresOncePerGesture() {
        var tracker = SwipeTracker()
        #expect(tracker.add(dx: 0, dy: -30) == nil)
        #expect(tracker.add(dx: 4, dy: -10) == .up)
        #expect(tracker.add(dx: 0, dy: 90) == nil)
    }

    @Test func swipingUpClosesUnlessSomethingScrollsThere() throws {
        let island = try laptop(), content = NSView(frame: CGRect(x: 0, y: 0, width: 600, height: 200))
        let list = NSScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 150)), rows = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        list.documentView = rows
        content.addSubview(list)
        let script = ScriptPointer.Catcher(frame: CGRect(x: 300, y: 0, width: 100, height: 150))
        content.addSubview(script)
        func swipe(_ x: CGFloat, _ y: CGFloat) -> NotchState.Phase {
            controller.show(on: island)
            controller.swipeUp(on: island, over: content, at: CGPoint(x: x, y: y))
            defer { controller.close() }
            return services.state.phase
        }
        #expect(swipe(100, 100) == .open && swipe(350, 100) == .open)
        #expect(swipe(100, 180) == .closed && swipe(500, 100) == .closed)
        rows.frame.size.height = 100
        #expect(swipe(100, 100) == .closed, "A short list has nothing to scroll")
    }

    /// The real lists have to be found the same way.
    @Test func aLongListInAPanelKeepsTheGesture() throws {
        let host = NSHostingView(rootView: FadingScroll { VStack { ForEach(0..<40) { Text("Row \($0)").frame(maxWidth: .infinity) } } }.frame(width: 300, height: 150))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 300, height: 150), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        controller.show(on: try laptop())
        controller.swipeUp(on: try laptop(), over: host, at: CGPoint(x: 150, y: 75))
        #expect(services.state.phase == .open)
        controller.close()
    }

    // MARK: Typing early

    /// People press the shortcut and type on. The panel never takes the keyboard here, so nothing leaves the test.
    @Test func lettersTypedBeforeTheFieldIsThereAreKept() async throws {
        let panel = NotchPanel(), field = NSTextField(frame: CGRect(x: 0, y: 0, width: 200, height: 24))
        func type(_ letters: String) {
            for letter in letters.map(String.init) {
                panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                                 characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: 0)!)
            }
        }
        panel.awaitField()
        type("sa")
        panel.contentView?.addSubview(field)
        panel.makeFirstResponder(field)
        type("fa")
        try await eventually("all of them") { field.currentEditor()?.string == "safa" }
        type("ri")
        #expect(field.currentEditor()?.string == "safari")
        panel.awaitField()
        type("lost")
        panel.forgetKeys()
        panel.makeFirstResponder(field)
        await Task.yield()
        #expect(field.currentEditor()?.string == "safari", "What was typed before it closed stays gone")
    }

    /// A page made only to fade away took longer than opening Search.
    @Test func whatFadesAwayIsWhatWasThere() throws {
        controller.toggle(.quick)
        #expect(services.state.shown.tall == .quick)
        controller.close()
        #expect(services.state.tall == nil && services.state.shown.tall == .quick)
        controller.show(on: try laptop(), solo: .notes)
        #expect(services.state.shown.tall == nil && services.state.shown.solo == .notes)
        controller.close()
        #expect(services.state.solo == nil && services.state.shown.solo == .notes)
        controller.show(on: try laptop())
        #expect(services.state.shown.tall == nil && services.state.shown.solo == nil)
        controller.close()
    }

    // MARK: Files

    @Test func onlyAFileOnItsWayCounts() {
        var judge = LandingJudge(seen: 4), reads = 0
        func isFile(_ count: Int, _ types: [NSPasteboard.PasteboardType]) -> Bool { judge.isFile(count: count) { types } }
        #expect(!isFile(4, [.fileURL]), "A window is dragged, and the last file is still on the pasteboard")
        #expect(isFile(5, [.fileURL]) && isFile(5, [PasteboardPromise.types[0]]))
        #expect(!isFile(5, [.URL, .string]) && !isFile(5, [.string]), "Tabs, bookmarks and text")
        judge.ended { reads += 1; return 5 }
        #expect(reads == 0 && isFile(5, [.fileURL]), "A click is no drag")
        judge.moved()
        judge.ended { reads += 1; return 5 }
        #expect(reads == 1 && !isFile(5, [.fileURL]))
    }

    @Test func theClosedNotchGrowsOnlyWhereTheFileIs() throws {
        let island = try laptop(), closed = services.layout(at: island.place)
        hand.point = CGPoint(x: Self.laptop.axis, y: 800)
        controller.fileMoved(isNear: true)
        #expect(services.state.landing == nil, "Still far")
        hand.point.y = 860
        controller.fileMoved(isNear: true)
        let landing = services.layout(at: island.place)
        #expect(services.state.landing == 1 && landing == .landing(island.place.metrics) && landing.size.height > closed.size.height)
        #expect(services.layout(at: try #require(controller.islands[2]).place).size.height < landing.size.height)
        // The file can be dropped on all of it.
        #expect(controller.isOnClosed(CGPoint(x: Self.laptop.axis, y: 905), of: island))
        hand.point.y = 845
        controller.fileMoved(isNear: true)
        #expect(services.state.landing == 1, "No flicker at the border")
        hand.point.y = 800
        controller.fileMoved(isNear: true)
        #expect(services.state.landing == nil && services.layout(at: island.place) == closed)
    }

    @Test func theNotchNeverStaysGrown() throws {
        hand.point = Self.camera
        controller.fileMoved(isNear: true)
        #expect(services.state.landing == 1, "At the very edge of the screen")
        controller.fileMoved(isNear: false)
        #expect(services.state.landing == nil)
        controller.fileMoved(isNear: true)
        controller.dragEntered(on: try laptop())
        controller.fileMoved(isNear: true)
        #expect(services.state.landing == nil)
        controller.close()
        controller.fill([1])
        controller.fileMoved(isNear: true)
        #expect(services.state.landing == nil, "Not over a full screen app")
        controller.fill([])
    }

    @Test func growingIsOffWithTheOptionOrWhenTheShelfOpensAnyway() {
        #expect(services.growsForFiles)
        services.preferences.values.shelfOptions.opensOnDrag = .always
        #expect(!services.growsForFiles)
        services.preferences.values.shelfOptions.opensOnDrag = .shaken
        services.preferences.values.growsForFiles = false
        #expect(!services.growsForFiles)
    }

    @Test(arguments: [NotchMetrics.sample, NotchMetrics(notchWidth: 180, height: 24, hasNotch: false), NotchMetrics(notchWidth: 180, height: 30, hasNotch: false, isFloating: true)])
    func theLandingIsRoomyAndLeavesTheWindowUnderItAlone(metrics: NotchMetrics) {
        let landing = NotchLayout.landing(metrics), closed = NotchLayout.closed(metrics, items: [], hud: nil)
        #expect(landing.size.width > closed.size.width + 40 && landing.windowSize.height <= metrics.height + 40 && landing.size.height >= closed.size.height + 20)
    }
}
