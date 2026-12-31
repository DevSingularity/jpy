import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// Windows are made but never shown, so nothing reaches the screen.
@MainActor @Suite struct StandaloneTests {
    private final class Desk {
        var areas = [CGRect(x: 0, y: 80, width: 1470, height: 840), CGRect(x: 1470, y: 0, width: 2560, height: 1400)]
        var pointer = CGPoint(x: 500, y: 500)
        var presented: [NSPanel] = []
        var focused: [NSPanel] = []
        var isClickInApp = true
    }

    private let desk = Desk()
    private let services: Services
    private let windows: StandaloneWindows
    private let defaults = MemoryDefaults()
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-windows-\(UUID().uuidString)")

    /// Real models, which do nothing before they start. Only Clocks, System, Timer, Mirror, Capture, a Shelf in memory and a Teleprompter with its own folder are opened, and none of them reads the user's files.
    init() {
        TestWindows.refusesOtherProcesses
        let preferences = Preferences(defaults: nil)
        services = Services(preferences: preferences, timer: TimerModel(preferences: preferences, defaults: defaults), shelf: ShelfModel(store: nil, preferences: preferences),
                            prompter: PrompterModel(preferences: preferences, directory: folder, defaults: nil))
        windows = Self.make(services, defaults, desk)
    }

    private static func make(_ services: Services, _ defaults: UserDefaults?, _ desk: Desk) -> StandaloneWindows {
        StandaloneWindows(services: services, defaults: defaults, screen: .init(
            present: { desk.presented.append($0) }, focus: { desk.focused.append($0) }, isClickInApp: { desk.isClickInApp }, areas: { desk.areas }, main: { desk.areas[0] }, pointer: { desk.pointer }))
    }

    private func clean() {
        windows.open.keys.forEach(windows.close)
    }

    private func panel(_ activity: ActivityID) throws -> StandalonePanel { try #require(windows.open[activity]?.panel) }

    private func key(_ code: UInt16, _ characters: String = "\u{1B}", _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    // MARK: Hiding from recordings

    /// macOS hides a window only once, so each time it is shown again a new one has to take over.
    @Test func hidingTheScriptAgainGetsANewWindow() async throws {
        defer { clean(); try? FileManager.default.removeItem(at: folder) }
        func hide(_ hides: Bool) { services.preferences.values.prompterOptions.hidesFromScreenSharing = hides }
        hide(true)
        windows.show(.prompter)
        services.prompter.paste((1...80).map { "Line \($0) of the script." }.joined(separator: "\n"))
        services.prompter.move(by: 7)
        services.prompter.isEditing = true
        desk.pointer = CGPoint(x: 600, y: 600)
        windows.drag(.prompter)
        desk.pointer = CGPoint(x: 640, y: 560)
        windows.drag(.prompter)
        windows.drop(.prompter)
        var old = try panel(.prompter)
        try await eventually("the editor") { old.contentView?.layoutSubtreeIfNeeded(); return editor(in: old.contentView) != nil }
        let text = try #require(editor(in: old.contentView)), frame = old.frame, position = services.prompter.position(at: .now)
        old.makeFirstResponder(text)
        text.setSelectedRange(NSRange(location: 12, length: 4))
        #expect(old.sharingType == .none && position > 0)
        for _ in 1...2 {
            hide(false)
            try await eventually("a new window") { windows.open[.prompter]?.panel !== old }
            let new = try panel(.prompter)
            #expect(new.sharingType != .none && new.frame == frame && old.contentView !== text.superview && !old.isVisible)
            #expect(new.firstResponder === text && text.selectedRange() == NSRange(location: 12, length: 4))
            #expect(windows.open[.prompter]?.isPinned == true && services.prompter.isEditing)
            #expect(services.prompter.position(at: .now) == position)
            hide(true)
            try await eventually("hidden") { new.sharingType == .none }
            #expect(try panel(.prompter) === new, "Hiding needs no other window")
            old = new
        }
        windows.togglePin(.prompter)
        services.prompter.isEditing = false
        old.sendEvent(try key(53))
        #expect(windows.open.isEmpty, "Escape still reaches it")
    }

    /// Everything a person does with the script window, and once more after jpy was quit.
    @Test func theScriptWindowKeepsItsPlacePinAndText() async throws {
        defer { clean(); try? FileManager.default.removeItem(at: folder) }
        services.preferences.values.prompterOptions.hidesFromScreenSharing = true
        windows.show(.prompter)
        let first = try panel(.prompter), start = first.frame
        #expect(windows.open[.prompter]?.isPinned == true && start.maxY == desk.areas[0].maxY)
        services.prompter.isEditing = true
        try await eventually("the editor") { first.contentView?.layoutSubtreeIfNeeded(); return editor(in: first.contentView) != nil }
        first.makeFirstResponder(try #require(editor(in: first.contentView)))
        for (code, letter) in [(4, "h"), (34, "i")] as [(UInt16, String)] { first.sendEvent(try key(code, letter)) }
        #expect(services.prompter.text == "hi")

        windows.drag(.prompter)
        desk.pointer = CGPoint(x: 430, y: 380)
        windows.drag(.prompter)
        windows.drop(.prompter)
        let moved = start.offsetBy(dx: -70, dy: -120)
        #expect(first.frame == moved)
        windows.togglePin(.prompter)
        windows.close(.prompter)
        windows.show(.prompter)
        let second = try panel(.prompter)
        #expect(second !== first && second.frame == moved && second.sharingType == .none && windows.open[.prompter]?.isPinned == false)
        windows.togglePin(.prompter)
        windows.close(.prompter)

        let preferences = Preferences(defaults: nil)
        let later = Services(preferences: preferences, timer: TimerModel(preferences: preferences, defaults: defaults),
                             prompter: PrompterModel(preferences: preferences, directory: folder, defaults: nil))
        let again = Self.make(later, defaults, desk)
        again.show(.prompter)
        #expect(again.open[.prompter]?.panel.frame == moved && again.open[.prompter]?.isPinned == true)
        try await eventually("the text is back") { later.prompter.text == "hi" }
        again.close(.prompter)
    }

    private func editor(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        return view as? NSTextView ?? view.subviews.lazy.compactMap { editor(in: $0) }.first
    }

    // MARK: Shaking a file

    private func dropped(_ text: String) -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return pasteboard
    }

    @Test func aShakeOpensTheShelfBesideThePointerAndLeavesTheKeyboard() async throws {
        defer { clean() }
        windows.showShelf(besideDragAt: CGPoint(x: 300, y: 500))
        let frame = try panel(.shelf).frame
        #expect(frame.minX == 332 && frame.minY < 500 && frame.maxY > 500)
        #expect(desk.presented.count == 1 && desk.focused.isEmpty)
        windows.dragEnded()
        try await eventually("it leaves, because nothing was dropped") { windows.open.isEmpty }
        windows.show(.shelf)
        #expect(try panel(.shelf).frame.midX == desk.areas[0].midX, "Its own place was not touched")
    }

    @Test func theShelfStaysAfterADrop() async throws {
        defer { clean() }
        windows.showShelf(besideDragAt: CGPoint(x: 300, y: 500))
        windows.dragEnded()
        // The drop can arrive after the button is up.
        let pasteboard = dropped("jpy")
        defer { pasteboard.releaseGlobally() }
        #expect(services.shelf.accept(pasteboard))
        try await eventually("the wait is over") { !windows.isWaitingForDrop }
        #expect(windows.open[.shelf] != nil)
    }

    @Test func aShelfThatWasOpenComesAndStays() throws {
        defer { clean() }
        windows.show(.shelf)
        windows.showShelf(besideDragAt: CGPoint(x: 3000, y: 700))
        #expect(try panel(.shelf).frame.minX == 3032)
        windows.dragEnded()
        #expect(!windows.isWaitingForDrop && windows.open[.shelf] != nil)
    }

    @Test func theShelfNeverOpensUnderThePointer() {
        let size = StandaloneView.size(isTall: false), small = CGRect(x: 0, y: 0, width: 1024, height: 740)
        for area in desk.areas + [small] {
            for x in stride(from: area.minX, through: area.maxX, by: 64) {
                for y in stride(from: area.minY, through: area.maxY, by: 40) {
                    let frame = WindowPlacement.frame(size: size, beside: CGPoint(x: x, y: y), areas: [area], main: area)
                    #expect(area.contains(frame) && !frame.contains(CGPoint(x: x, y: y)), "\(x), \(y) in \(area)")
                }
            }
        }
    }

    // MARK: Running

    @Test func runsOnlyWhileItsWindowIsOpen() {
        defer { clean() }
        #expect(!services.preferences.values.running.contains(.clocks) && !services.clocks.isTicking)
        windows.show(.clocks)
        #expect(services.clocks.isTicking)
        windows.close(.clocks)
        #expect(!services.clocks.isTicking && windows.open.isEmpty && !windows.isWatchingClicks)
    }

    @Test func openingTwiceBringsTheFirstForward() throws {
        defer { clean() }
        windows.show(.clocks)
        let first = try panel(.clocks)
        windows.show(.clocks)
        #expect(try panel(.clocks) === first && desk.presented.count == 2 && desk.presented[1] === first)
        // Counted once, so one close is enough.
        windows.toggle(.clocks)
        #expect(!services.clocks.isTicking)
        windows.toggle(.clocks)
        #expect(services.clocks.isTicking)
    }

    /// Shown again without the keyboard, which stays with the app the text goes into.
    @Test func theCaptureWindowStaysOutOfThePicture() async throws {
        defer { clean() }
        services.capture.loadDemo(reading: nil)
        windows.show(.capture)
        #expect(desk.presented.count == 1 && desk.focused.count == 1)
        services.capture.loadDemo(reading: nil, phase: .selecting)
        windows.clickedElsewhere()
        #expect(windows.open[.capture] != nil, "Selecting is not leaving")
        try await Task.sleep(for: .milliseconds(20))
        services.capture.loadDemo(reading: CaptureDemo.reading)
        try await eventually("it is back") { desk.presented.count == 2 }
        #expect(desk.focused.count == 1)
        windows.clickedElsewhere()
        #expect(windows.open.isEmpty)
    }

    @Test func theNotchAndAWindowShareOneRun() {
        defer { clean() }
        services.viewAppeared(.clocks)
        windows.show(.clocks)
        services.viewDisappeared(.clocks)
        #expect(services.clocks.isTicking, "The window still shows it")
        services.viewAppeared(.clocks)
        windows.close(.clocks)
        #expect(services.clocks.isTicking, "The notch still shows it")
        services.viewDisappeared(.clocks)
        #expect(!services.clocks.isTicking)
    }

    @Test func nothingInTheNotchReacts() throws {
        defer { clean() }
        windows.show(.clocks)
        let window = try #require(windows.open[.clocks])
        window.state.holds = 2
        window.state.solo = .clocks
        window.state.tall = .clipboard
        #expect(services.state.holds == 0 && services.state.solo == nil && services.state.tall == nil && services.state.phase == .closed)
        #expect(!window.isTall, "Only the clipboard has a second screen")
    }

    @Test func eachViewHoldsForItself() {
        let notch = NotchState(), window = NotchState()
        services.notes.setFocused(true, state: notch)
        services.notes.setFocused(true, state: window)
        services.notes.setFocused(false, state: window)
        #expect(notch.holds == 1 && window.holds == 0)
        services.notes.setFocused(false, state: notch)
        #expect(notch.holds == 0)
        // The shelf gives a hold back to whoever it took it from.
        let actions = ShelfModel(store: nil).actions
        actions.state = notch
        actions.hold(.share)
        actions.state = window
        actions.release(.share)
        #expect(notch.holds == 0 && window.holds == 0)
    }

    @Test func aTimerStillEndsAfterItsWindowIsClosed() async throws {
        services.preferences.values.timerSound = false
        services.preferences.values.pages = [Page(left: .calendar, right: nil)]
        services.preferences.values.compactOrder = []
        defer {
            services.timer.stop()
            clean()
        }
        windows.show(.timer)
        services.timer.cancelTimer()
        services.timer.setDuration(1)
        services.timer.startTimer()
        windows.close(.timer)
        #expect(services.timer.countdown.isRunning && !services.timer.isTicking)
        try await eventually("the timer ends") { !services.timer.countdown.isRunning }
    }

    // MARK: Closing

    @Test func escapeAndClicksElsewhereCloseUnlessPinned() throws {
        defer { clean() }
        windows.show(.clocks)
        windows.show(.system)
        #expect(windows.isWatchingClicks)
        windows.togglePin(.system)
        windows.clickedElsewhere()
        #expect(Set(windows.open.keys) == [.system] && !windows.isWatchingClicks)
        try panel(.system).sendEvent(key(53))
        #expect(windows.open[.system] != nil)
        windows.togglePin(.system)
        try panel(.system).sendEvent(key(53))
        #expect(windows.open.isEmpty)
    }

    @Test func escapeLeavesAFormBeforeItClosesTheWindow() throws {
        defer { clean() }
        windows.show(.clocks)
        services.clocks.beginAdding()
        try panel(.clocks).sendEvent(key(53))
        #expect(!services.clocks.isAdding && windows.open[.clocks] != nil)
        try panel(.clocks).sendEvent(key(53))
        #expect(windows.open.isEmpty)
    }

    @Test func anotherWindowOfJPYTakingTheKeyboardClosesIt() throws {
        defer { clean() }
        windows.show(.clocks)
        windows.show(.system)
        windows.togglePin(.system)
        let popover = offscreen(NSView(), CGSize(width: 10, height: 10)), settings = offscreen(NSView(), CGSize(width: 10, height: 10))
        try panel(.clocks).addChildWindow(popover, ordered: .above)
        windows.tookKeyboard(try panel(.system))
        windows.tookKeyboard(popover)
        #expect(windows.open.count == 2, "Its own popover and another component do not close it")
        try panel(.clocks).removeChildWindow(popover)
        windows.open[.clocks]?.state.holds = 1
        windows.tookKeyboard(settings)
        #expect(windows.open.count == 2, "A menu or typing keeps it")
        windows.open[.clocks]?.state.holds = 0
        // Not posted, because tests that run beside this one listen too.
        windows.tookKeyboard(settings)
        #expect(Set(windows.open.keys) == [.system])
    }

    @Test func theHistoryClosesBackToWhereItWas() async throws {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        let windows = Self.make(services, nil, desk)
        defer { windows.close(.clipboard) }
        windows.show(.clipboard)
        windows.togglePin(.clipboard)
        let window = try #require(windows.open[.clipboard]), panel = try #require(window.panel)
        panel.setFrameOrigin(CGPoint(x: 300, y: 90))
        let low = panel.frame
        window.state.tall = .clipboard
        try await eventually("it grows") { panel.frame.height > low.height }
        #expect(panel.frame.minY == 80, "Pushed up to fit")
        window.state.tall = nil
        try await eventually("it shrinks") { panel.frame.height == low.height }
        #expect(panel.frame == low)

        window.state.tall = .clipboard
        try await eventually("it grows again") { panel.frame.height > low.height }
        windows.drag(.clipboard)
        desk.pointer.x += 40
        windows.drag(.clipboard)
        windows.drop(.clipboard)
        let top = panel.frame.maxY
        window.state.tall = nil
        try await eventually("it shrinks again") { panel.frame.height == low.height }
        #expect(CGPoint(x: panel.frame.minX, y: panel.frame.maxY) == CGPoint(x: 340, y: top), "Dragged there, so it stays")
    }

    @Test func aMessageFromMacOSIsNotAClickElsewhere() {
        defer { clean() }
        windows.show(.clocks)
        desk.isClickInApp = false
        windows.clickedElsewhere()
        #expect(windows.open[.clocks] != nil)
        desk.isClickInApp = true
        windows.clickedElsewhere()
        #expect(windows.open.isEmpty)
    }

    @Test func aShortcutCanLeaveTheKeyboardAlone() {
        defer { clean() }
        windows.show(.clocks, takingKeyboard: false)
        #expect(desk.presented.count == 1 && desk.focused.isEmpty)
        windows.show(.clocks)
        #expect(desk.presented.count == 2 && desk.focused.count == 1)
    }

    @Test func commandWClosesAlsoWhenPinned() throws {
        defer { clean() }
        windows.show(.system)
        windows.togglePin(.system)
        #expect(try panel(.system).performKeyEquivalent(with: key(13, "w", .command)))
        #expect(windows.open.isEmpty)
        #expect(windows.open[.system] == nil)
        windows.show(.system)
        #expect(windows.open[.system]?.isPinned == true, "The pin is remembered")
    }

    @Test func aMenuOrTypingKeepsItOpen() throws {
        defer { clean() }
        windows.show(.clocks)
        windows.open[.clocks]?.state.holds += 1
        windows.clickedElsewhere()
        #expect(windows.open[.clocks] != nil)
        windows.open[.clocks]?.state.holds -= 1
        windows.clickedElsewhere()
        #expect(windows.open.isEmpty)
    }

    @Test func aPinnedWindowRestsWhileTheDisplayIsOff() {
        defer { clean() }
        windows.show(.clocks)
        windows.togglePin(.clocks)
        windows.show(.system)
        // Posted to our own handler only: other tests listen to the real notifications.
        windows.rest(.locked)
        windows.rest(.displayOff)
        #expect(!services.clocks.isTicking && Set(windows.open.keys) == [.clocks])
        windows.wake(.displayOff)
        #expect(!services.clocks.isTicking, "Still behind the lock screen")
        windows.wake(.locked)
        #expect(services.clocks.isTicking)
        windows.close(.clocks)
        #expect(!services.clocks.isTicking)
    }

    /// Undo is the only way back to a file that jpy alone has.
    @Test func thePinnedShelfKeepsItsUndoWhileTheDisplayIsOff() throws {
        defer { clean() }
        windows.show(.shelf)
        try #require(windows.open[.shelf]?.isPinned == true)
        let pasteboard = dropped("jpy")
        defer { pasteboard.releaseGlobally() }
        #expect(services.shelf.accept(pasteboard))
        services.shelf.clear()
        windows.rest(.displayOff)
        windows.wake(.displayOff)
        services.shelf.undoRemove()
        #expect(services.shelf.items.count == 1)
        services.shelf.clear()
        windows.close(.shelf)
        #expect(services.shelf.undoable == nil, "Closing it ends the undo as before")
    }

    @Test func theCameraWaitsForItsButton() {
        defer { clean() }
        windows.show(.mirror)
        #expect(services.mirror.phase == .off)
    }

    @Test func theFrontAppKeepsItsPlace() throws {
        defer { clean() }
        windows.show(.clocks)
        let panel = try panel(.clocks)
        #expect(panel.styleMask.contains(.nonactivatingPanel) && panel.canBecomeKey && !panel.canBecomeMain && panel.level == .floating)
    }

    // MARK: Placing

    @Test func remembersWhereItWasDragged() throws {
        defer { clean() }
        windows.show(.clocks)
        let start = try panel(.clocks).frame
        // SwiftUI gestures do not run in a window that is never shown, so this starts where the gesture ends up.
        for step in [0, 0.5, 1.0] {
            desk.pointer = CGPoint(x: 500 - 60 * step, y: 500 + 40 * step)
            windows.drag(.clocks)
        }
        windows.drop(.clocks)
        let moved = start.offsetBy(dx: -60, dy: 40)
        #expect(try panel(.clocks).frame == moved)
        windows.close(.clocks)
        // A relaunch.
        let again = Self.make(services, defaults, desk)
        again.show(.clocks)
        #expect(again.open[.clocks]?.panel.frame == moved)
        again.close(.clocks)
    }

    @Test func aWindowFromAMissingDisplayComesBack() throws {
        defer { clean() }
        var places = WindowPlaces(defaults: defaults)
        places[.clocks].corner = CGPoint(x: 2600, y: 900)
        let windows = Self.make(services, defaults, desk)
        windows.show(.clocks)
        #expect(windows.open[.clocks]?.panel.frame.minX == 2600)
        let second = desk.areas.removeLast()
        windows.displaysChanged()
        let frame = try #require(windows.open[.clocks]?.panel.frame)
        #expect(desk.areas[0].contains(frame))
        desk.areas.append(second)
        windows.displaysChanged()
        #expect(windows.open[.clocks]?.panel.frame.minX == 2600, "Its own display is back")
        windows.close(.clocks)
    }

    @Test func placesWindowsWholeAndApart() {
        let main = CGRect(x: 0, y: 80, width: 1470, height: 840), size = CGSize(width: 640, height: 210)
        func frame(_ corner: CGPoint?, taken: [CGPoint] = [], top: Bool = false) -> CGRect {
            WindowPlacement.frame(size: size, corner: corner, startsAtTop: top, areas: [main], main: main, taken: taken)
        }
        #expect(main.contains(frame(CGPoint(x: 1400, y: 100))) && main.contains(frame(CGPoint(x: -500, y: 1000))))
        #expect(frame(nil).midX == main.midX && frame(nil, top: true).maxY == main.maxY)
        let first = frame(nil), second = frame(nil, taken: [CGPoint(x: first.minX, y: first.maxY)])
        #expect(second.origin != first.origin && main.contains(second))
        let tiny = CGRect(x: 0, y: 0, width: 300, height: 100)
        let kept = WindowPlacement.frame(size: size, corner: CGPoint(x: 10, y: 90), startsAtTop: false, areas: [tiny], main: tiny)
        #expect(kept.minX == 0 && kept.maxY == 100, "The header stays reachable")
    }

    // MARK: Links

    @Test func linksOpenComponentsAndNothingElse() throws {
        #expect(ActivityID(link: try #require(URL(string: "jpy://open/clocks"))) == .clocks)
        for activity in ActivityID.allCases where activity != .script { #expect(activity.link.flatMap(ActivityID.init(link:)) == activity) }
        #expect(ActivityID.script.link == nil)
    }

    @Test(arguments: [
        "jpy://open/script", "jpy://open/%73cript", "jpy://open/%63locks", "jpy://open/clocks/", "jpy://open//clocks", "jpy://open/clocks/../script",
        "jpy://open/clocks?run=rm", "jpy://open/mirror?start=1", "jpy://open/clocks#x", "jpy://open/clocks;x", "jpy://user:pw@open/clocks", "jpy://open:80/clocks",
        "jpy://run/clocks", "jpy://open", "jpy://open/", "jpy://", "jpy:open/clocks", "jpy:///open/clocks", "jpy://open/CLOCKS", "jpy://open/clocks%00",
        "jpy://open/clocks%0A", "http://open/clocks", "file:///open/clocks", "jpy://open/settings", "jpy://open/timer/600", "jpy://open/note?text=hi", "javascript:alert(1)",
    ])
    func refusesOtherLinks(_ text: String) {
        if let url = URL(string: text) { #expect(ActivityID(link: url) == nil) }
    }

    // MARK: Shortcuts

    @Test func shortcutsStayWhenSwitchingSetups() throws {
        var values = PreferenceValues()
        values.addSetup(named: "Work")
        let work = try #require(values.activeSetup)
        values.addSetup(named: "Travel")
        values.standaloneOptions.shortcuts = [.clocks: HotKey(keyCode: 8, modifiers: [.control, .option])]
        let recorded = values.standaloneOptions
        values.switchTo(work)
        #expect(values.standaloneOptions == recorded)
        #expect(SetupFile.rules.keys.allSatisfy { !$0.hasPrefix("standaloneOptions") })
    }

    @Test func shortcutsSurviveARoundTrip() throws {
        var values = PreferenceValues()
        #expect(values.standaloneOptions.shortcuts.isEmpty)
        let key = HotKey(keyCode: 8, modifiers: [.control, .option])
        values.standaloneOptions.shortcuts[.clocks] = key
        let restored = Preferences.decode(Preferences.encode(values))
        #expect(restored == values && restored.standaloneOptions.shortcuts == [.clocks: key])
        #expect(restored.namedShortcuts(except: .quick).contains { $0.key == key && $0.name == "Clocks window" })
        #expect(!restored.namedShortcuts(except: .component(.clocks)).contains { $0.key == key })
        values.standaloneOptions.shortcuts[.clocks] = nil
        #expect(Preferences.decode(Preferences.encode(values)).standaloneOptions.shortcuts.isEmpty)
    }

    // MARK: Search

    private func search(_ perform: @escaping (QuickCommand) -> Void) -> QuickModel {
        let model = QuickModel(preferences: services.preferences, folder: folder, finder: NoFiles())
        model.perform = perform
        return model
    }

    @Test func returnOpensWhereAComponentLives() throws {
        var ran: [QuickCommand] = []
        let model = search { ran.append($0) }, paster = Paster(preferences: services.preferences, dismiss: {})
        model.query = "clocks"
        let clocks = try #require(model.selected)
        #expect(clocks.component == .clocks && clocks.detail == "In a window" && clocks.primaryTitle(pastes: true) == "Open in a window")
        model.run(clocks, paster: paster)
        model.run(clocks, secondary: true, paster: paster)
        model.query = "open weather"
        let weather = try #require(model.selected)
        #expect(weather.detail == "In the notch" && weather.secondaryTitle(pastes: true) == "Open in a window")
        model.run(weather, paster: paster)
        model.run(weather, secondary: true, paster: paster)
        #expect(ran == [.open(.clocks, .window), .open(.clocks, .notch), .open(.weather, .notch), .open(.weather, .window)])
        try? FileManager.default.removeItem(at: folder)
    }

    @Test(arguments: [("caffeine", ActivityID.tools), ("webcam", .mirror), ("time zone", .clocks), ("airpods", .devices), ("pomodoro", .timer), ("autocue", .prompter),
                      ("code review", .pulls), ("scratchpad", .notes), ("cpu", .system), ("forecast", .weather), ("todoist", .tasks)])
    func findsComponentsByOtherWords(_ word: String, _ activity: ActivityID) {
        let model = search { _ in }
        model.query = word
        #expect(model.items.first?.component == activity)
    }

    @Test func everyComponentIsFoundByItsName() {
        let model = search { _ in }
        for activity in ActivityID.allCases {
            model.query = activity.title
            #expect(model.items.contains { $0.component == activity }, "\(activity.title)")
        }
    }

    @Test func theGridStartsWithTheLastUsed() throws {
        let model = search { _ in }, paster = Paster(preferences: services.preferences, dismiss: {})
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(model.sections.map(\.isGrid) == [true] && model.items.count == ActivityID.allCases.count)
        for name in ["mirror", "clocks"] {
            model.query = name
            model.run(try #require(model.items.first { $0.component != nil }), paster: paster)
        }
        model.query = ""
        #expect(model.items.prefix(2).map(\.component) == [.clocks, .mirror] && model.selected?.component == .clocks)
        #expect(Set(model.items.compactMap(\.component)).count == ActivityID.allCases.count)
        model.options.showsRecent = false
        #expect(model.items.first?.component == ActivityID.allCases.first, "Habits stay private")
    }

    @Test func arrowsMoveInTheGrid() {
        // 19 in rows of 7, then 2 rows.
        func go(_ move: QuickMove, _ index: Int, _ count: Int = 21) -> Int { move.target(from: index, grid: 19, count: count, columns: 7) }
        #expect(go(.right, 0) == 1 && go(.left, 0) == 18 && go(.right, 18) == 0)
        #expect(go(.down, 0) == 7 && go(.down, 13) == 18 && go(.down, 14) == 19 && go(.down, 19) == 20 && go(.down, 20) == 0)
        #expect(go(.up, 0) == 20 && go(.up, 19) == 14 && go(.up, 8) == 1 && go(.left, 19) == 19)
        #expect(go(.down, 15, 19) == 1 && go(.up, 0, 19) == 18)
        for index in 0..<21 { for move in [QuickMove.up, .down, .left, .right] { #expect((0..<21).contains(go(move, index))) } }
        #expect(ActivityID.allCases.count <= QuickGrid.columns * 3, "A fourth row would push the page under the search field.")
        #expect(QuickMove.up.target(from: 0, grid: 0, count: 5) == 4 && QuickMove.down.target(from: 4, grid: 0, count: 5) == 0)
    }
}

/// Keeps Spotlight, and with it the user's files, out of the tests.
private struct NoFiles: FileFinder {
    func files(named words: [String], opened: Bool) async -> [FileEntry] { [] }
}
