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
        TestWindows.refusesOtherProcesses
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

    /// The text view of a note keeps the focus when another app takes the keyboard, and holds the panel with it.
    @Test func aNoteLetsGoOnceTheKeyboardIsElsewhere() throws {
        let island = try laptop(), note = NoteTextView.make()
        note.onFocusChange = { [services] in services.state.holds += $0 ? 1 : -1 }
        controller.open()
        let content = try #require(island.panel.contentView)
        content.addSubview(note)
        defer { note.removeFromSuperview() }
        #expect(island.panel.makeFirstResponder(note) && services.state.holds == 1)
        hand.point = CGPoint(x: 100, y: 500)
        (0..<4).forEach { _ in controller.watchPointer() }
        #expect(services.state.phase == .open, "Somebody types")
        controller.keyboardLeft()
        (0..<2).forEach { _ in controller.watchPointer() }
        #expect(services.state.phase == .closed && services.state.holds == 0)
        controller.close()
    }

    /// Everything happens in one step, so no other test sees the setting.
    @Test func withReduceMotionThePanelFadesInsteadOfCutting() throws {
        let method = try #require(class_getInstanceMethod(NSWorkspace.self, NSSelectorFromString("accessibilityDisplayShouldReduceMotion")))
        let reduces: @convention(block) (NSWorkspace) -> Bool = { _ in true }
        let usual = method_setImplementation(method, imp_implementationWithBlock(reduces))
        defer { method_setImplementation(method, usual) }
        services.loadDemo()
        services.state.phase = .open
        let host = NSHostingView(rootView: NotchRootView(services: services).environment(\._accessibilityReduceMotion, true))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 700, height: 240), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil }
        func layers(after seconds: Double) -> Int {
            func count(_ layer: CALayer) -> Int { (layer.sublayers ?? []).reduce(1) { $0 + count($1) } }
            RunLoop.main.run(until: Date() + seconds)
            host.layoutSubtreeIfNeeded()
            return host.layer.map(count) ?? 0
        }
        let open = layers(after: 0.3), start = Date()
        services.state.phase = .closed
        while layers(after: 0.01) > open / 2, Date().timeIntervalSince(start) < 20 {}
        // A busy Mac only makes this longer.
        let stayed = Date().timeIntervalSince(start)
        #expect(stayed > 0.12 && stayed < 20, "Gone after \(stayed) s")
    }

    // MARK: Clicking

    @Test func theSecondClickOfTwoPressesNothingInThePanel() throws {
        let island = try laptop()
        func click(_ count: Int) throws -> Bool {
            controller.handle(try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 5, y: 5), modifierFlags: [], timestamp: 0, windowNumber: island.panel.windowNumber,
                                                              context: nil, eventNumber: 0, clickCount: count, pressure: 1)))
        }
        #expect(try !click(1))
        controller.clicked(on: island, at: Self.camera)
        #expect(services.state.phase == .open)
        #expect(try click(2) && click(3), "They belong to the click that opened it")
        #expect(try !click(1) && !click(2), "A new one is for the panel, also when it is double")
        controller.close()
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

    /// The tiles of both pages stand in the same places, so a fade between them looks like a blink, and both at once cannot be read. A busy Mac sees fewer moments, never a wrong one.
    @Test func thePanelStaysLitWhileAPageTurns() throws {
        services.loadDemo()
        services.state.phase = .open
        let size = CGSize(width: 760, height: 240)
        let window = Renderer.offscreen(NotchRootView(services: services).frame(width: size.width, height: size.height).background { Color.black }, size: size)
        func light() throws -> Double {
            let picture = try #require(window.contentView.flatMap(Renderer.snapshot).flatMap(NSBitmapImageRep.init(data:)))
            // Between the edges of the left tile, where the rows of both pages have something to read.
            var sum = 0.0
            for x in stride(from: picture.pixelsWide / 8, to: picture.pixelsWide * 4 / 9, by: 6) {
                for y in stride(from: picture.pixelsHigh / 5, to: picture.pixelsHigh * 4 / 5, by: 9) { sum += Double(picture.colorAt(x: x, y: y)?.brightnessComponent ?? 0) }
            }
            return sum
        }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date() + seconds) }
        wait(0.6)
        let before = try light()
        services.select(page: 1)
        var during: [Double] = []
        for _ in 0..<12 {
            wait(0.02)
            during.append(try light())
        }
        wait(0.6)
        let after = try light()
        #expect(before > 0 && during.allSatisfy { $0 > min(before, after) * 0.75 && $0 < max(before, after) * 1.25 }, "\(before) \(during) \(after)")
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
        var judge = LandingJudge(seen: 4)
        func isFile(_ count: Int, _ types: [NSPasteboard.PasteboardType]) -> Bool { judge.isFile(count: count) { types } }
        #expect(!isFile(4, [.fileURL]), "A window is dragged, and the last file is still on the pasteboard")
        #expect(isFile(5, [.fileURL]) && isFile(5, [PasteboardPromise.types[0]]))
        #expect(!isFile(5, [.URL, .string]) && !isFile(5, [.string]), "Tabs, bookmarks and text")
        judge.pressed(count: 5)
        #expect(!isFile(5, [.fileURL]), "The next press, on a window")
        // Dragged out of the shelf, a file changes the number and nothing says that it ended.
        judge.pressed(count: 6)
        #expect(!isFile(6, [.fileURL]) && isFile(7, [.fileURL]))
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

    /// The release of the button goes to the lock screen, so nothing says that the file is gone.
    @Test func aFileHeldWhileTheMacLocksLeavesTheNotchSmall() throws {
        let island = try laptop(), closed = services.layout(at: island.place)
        controller.closeWhenNobodyIsThere()
        hand.point = Self.camera
        controller.fileMoved(isNear: true)
        try #require(services.layout(at: island.place) == .landing(island.place.metrics))
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(services.state.landing == nil && services.layout(at: island.place) == closed)
    }

    /// The usual place for a second display is above a MacBook.
    @Test func aFileOnTheDisplayAboveIsNotNear() throws {
        let above = NotchDisplay(id: 3, frame: CGRect(x: -500, y: 956, width: 2560, height: 1440))
        for choice in [DisplayChoice.notch, .every] {
            services.preferences.values.display = choice
            let controller = NotchController(services: services, connected: { [Self.laptop, above] }, pointer: Pointer(location: { [hand] in hand.point })) { _ in }
            for y in [1000.0, 1500, 2300] {
                hand.point = CGPoint(x: Self.laptop.axis, y: y)
                controller.fileMoved(isNear: true)
                #expect(services.state.landing == nil, "\(choice), \(Int(y - 956)) points up on the other display")
            }
            hand.point.y = 940
            controller.fileMoved(isNear: true)
            #expect(services.state.landing == 1)
            controller.fileMoved(isNear: false)
        }
    }

    @Test func growingIsOffWithTheOptionOrWhenTheShelfOpensAnyway() {
        #expect(services.growsForFiles)
        services.preferences.values.shelfOptions.opensOnDrag = .always
        #expect(!services.growsForFiles)
        services.preferences.values.remove(.shelf)
        #expect(services.growsForFiles, "Out of the notch, the shelf opens for nothing")
        services.preferences.values.add(.shelf)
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
