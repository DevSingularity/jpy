import AppKit
import SwiftUI
@testable import JPYKit

// MARK: What it does

extension Check {
    func behave() async {
        NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
        fill()
        services.preferences.values.display = .every
        services.preferences.values.compactOrder = [.timer, .calendar]
        controller.start()
        // From the start, so a click that takes the keyboard without need shows.
        if nobodyTypes { pretendKeyboard() }
        await wait(1)
        let windows = visible.count
        expectInPlace("closed on the notch")
        expectInPlace("closed on the other display", 2)
        picture("closed")
        await hover()
        await swipeDown()
        await interrupt(windows)
        await panel()
        await keyboard()
        await mishaps()
        await closedForms()
        await theMac()
        await settings()
        expect("no window left behind", visible.count == windows, "\(visible)")
    }

    private func hover() async {
        let camera = CGPoint(x: Self.laptop.axis, y: 945)
        // Taken the moment it opens, before the first drawing.
        let start = CACurrentMediaTime()
        nonisolated(unsafe) var took = 0.0
        withObservationTracking { _ = state.phase } onChange: { took = CACurrentMediaTime() - start }
        enter(camera)
        _ = await until { isOpen }
        expect("hover opens after its delay", took > 0.11 && took < (isRunner ? 2 : 0.25), "\(took)")
        print(String(format: "        after %.0f ms, set to 120", took * 1000))
        await wait(0.6)
        pointer = Self.far
        let closing = await until { !isOpen }
        expect("leaving closes", closing != nil)
        leave()
        await wait(1)
        expectInPlace("back to the closed size")
        isPressed = true
        enter(camera)
        await wait(0.4)
        isPressed = false
        await wait(0.3)
        expect("a drag across opens nothing", !isOpen)
        leave()
        let bubble = CGPoint(x: laptop.panel.frame.maxX - 10, y: 940)
        enter(bubble)
        state.pageIndex = 2
        expect("the bubble opens its own component", await until { isOpen } != nil && state.pageIndex == 0, "page \(state.pageIndex)")
        await closed()
        for _ in 0..<100 { enter(camera); await wait(0.004); leave(); await wait(0.002) }
        await wait(0.4)
        expect("100 passes open nothing", !isOpen && !controller.isWatching)
    }

    /// The pointer rests on the camera during a swipe, so each of the two is also tried without the other.
    private func swipeDown() async {
        let camera = CGPoint(x: Self.laptop.axis, y: 945), usual = services.preferences.values
        services.preferences.values.opensOnHover = false
        enter(camera)
        await wait(0.5)
        expect("with hover off, resting opens nothing", !isOpen)
        await swipe(dx: 0, dy: 60)
        expect("and a swipe down does", isOpen)
        await wait(0.6)
        let page = state.pageIndex
        await swipe(dx: 0, dy: 60)
        await wait(0.6)
        expect("a second swipe down changes nothing", isOpen && state.pageIndex == page)
        await swipe(dx: 0, dy: -80)
        expect("a swipe up closes", !isOpen)
        await closed()
        (services.preferences.values.opensOnHover, services.preferences.values.hoverDelay) = (true, 1)
        enter(camera)
        await swipe(dx: 0, dy: 60)
        expect("with hover on, a swipe does not wait for it", isOpen)
        await wait(1.2)
        expect("and stays open when the wait is over", isOpen)
        await closed()
        services.preferences.values = usual
    }

    private func interrupt(_ windows: Int) async {
        for pause in [0.02, 0.06, 0.12, 0.2, 0.35] {
            for _ in 0..<2 {
                controller.show(on: laptop)
                await wait(pause)
                let covers = laptop.panel.frame.contains(services.layout(at: laptop.place).windowFrame(on: Self.laptop))
                if !covers { expect("window covers the panel after \(pause) s", false) }
                controller.close()
                await wait(pause)
            }
            await wait(1)
            expectInPlace("closed after stops at \(pause) s")
            controller.show(on: laptop)
            await wait(pause)
            controller.close()
            await wait(pause)
            controller.show(on: laptop)
            await wait(1)
            expectInPlace("open after stops at \(pause) s")
            await closed()
        }
        for _ in 0..<100 { controller.show(on: laptop); await wait(0.004); controller.close(); await wait(0.004) }
        await wait(1)
        expectInPlace("100 fast rounds end closed")
        expect("and leave no window", visible.count == windows && !controller.isWatching)
    }

    private func panel() async {
        await open()
        picture("open")
        for (index, page) in services.preferences.values.pages.enumerated().reversed() {
            let label = [page.left, page.right].compactMap { $0?.title }.joined(separator: " and ")
            guard let tab = find(label) else { expect("tab \(label) is there", false); continue }
            await click(tab, in: laptop.panel)
            expect("tab \(label), first click, no keyboard", state.pageIndex == index && !laptop.panel.isKeyWindow,
                   "page \(state.pageIndex), key \(laptop.panel.isKeyWindow), \(type(of: laptop.panel.firstResponder!)), \(whoAsked)")
        }
        state.pageIndex = 0
        await swipe(dx: -80, dy: 0)
        expect("swipe left goes on", state.pageIndex == 1, "\(state.pageIndex)")
        await swipe(dx: 80, dy: 0)
        expect("swipe right goes back", state.pageIndex == 0, "\(state.pageIndex)")
        if let gear = find("Settings") { await click(gear, in: laptop.panel) }
        expect("the gear asks for settings", asked == [.general])
        services.hud.show(HardwareMonitor.demoEvents[0].1, for: 0.4)
        await wait(0.1)
        expectInPlace("volume while open changes nothing")
        await closed()
        enter(CGPoint(x: Self.laptop.axis, y: 945))
        _ = await until { isOpen }
        expect("opened by hover, Escape stays with the app in front", isOpen && !controller.takesEscape && !escapeKey.isTaken)
        await closed()
        await click(CGPoint(x: Self.laptop.axis, y: 940), in: laptop.panel)
        expect("opened by a click, the panel takes Escape", controller.takesEscape && escapeKey.isTaken == nobodyTypes)
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: nil)
        expect("a menu gets Escape first", !escapeKey.isTaken && !controller.takesEscape)
        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: nil)
        expect("and gives it back", controller.takesEscape)
        // What macOS calls when the key goes down.
        escapeKey.press()
        expect("Escape closes it and goes back to the app in front", !isOpen && !escapeKey.isTaken)
        await closed()
        await click(CGPoint(x: Self.laptop.axis, y: 940), in: laptop.panel)
        expect("a click opens the page with the timer it shows", isOpen && state.pageIndex == 1, "page \(state.pageIndex)")
        await closed()
        await swipe(dx: 0, dy: 60)
        expect("swipe down opens", isOpen)
        await closed()
    }

    private func keyboard() async {
        guard nobodyTypes else { return print("  skip  keyboard, the screen is not locked") }
        await open()
        if let add = find("Add an event") ?? find("New event") { await click(add, in: laptop.panel) }
        await wait(0.3)
        expect("+ in Calendar opens its field on the first click", services.calendar.draft != nil)
        expect("and only then takes the keyboard", laptop.panel.isKeyWindow && laptop.panel.isTyping, "key \(laptop.panel.isKeyWindow), \(type(of: laptop.panel.firstResponder!))")
        for (letter, code) in [("t", 17), ("e", 14), ("a", 0)] as [(String, UInt16)] { await press(letter, code: code) }
        expect("typing arrives", services.calendar.draft?.text == "tea", services.calendar.draft?.text ?? "none")
        pointer = Self.far
        await wait(1)
        expect("typing keeps it open", isOpen)
        picture("typing")
        pointer = CGPoint(x: Self.laptop.axis, y: 900)
        await escape()
        expect("Escape leaves the field first", isOpen && services.calendar.draft == nil)
        await escape()
        expect("then closes and gives the keyboard back", !isOpen && !laptop.panel.isKeyWindow)
        await closed()

        await open { $0.solo = .countdown }
        services.countdown.setVisible(true)
        services.countdown.newDraft()
        laptop.panel.makeKey()
        await wait(0.3)
        await escape()
        expect("Escape leaves the date form first", isOpen && services.countdown.draft == nil)
        await escape()
        expect("then the panel", !isOpen)
        services.countdown.setVisible(false)
        await closed()

        for activity in [ActivityID.shelf, .tasks, .clocks, .prompter] {
            await open { $0.solo = activity }
            await click(CGPoint(x: Self.laptop.axis, y: 940), in: laptop.panel)
            expect("a click beside \(activity.title) leaves the keyboard alone", isOpen && !laptop.panel.isKeyWindow, "open \(isOpen), key \(laptop.panel.isKeyWindow), \(type(of: laptop.panel.firstResponder!))")
        }
        await open { $0.solo = .clocks }
        if let next = find("Next day") { await click(next, in: laptop.panel) } else { expect("Clocks has an arrow to the next day", false) }
        expect("a click on the day arrow in Clocks leaves the keyboard with the app in front", isOpen && !laptop.panel.isKeyWindow)
        if let time = find("Time to compare") { await click(time, in: laptop.panel) }
        await wait(0.3)
        let focused = laptop.panel.firstResponder as? NSView
        expect("a click on the hours in Clocks takes it", laptop.panel.isKeyWindow,
               "\(type(of: laptop.panel.firstResponder!)), under the pointer \(focused.map { $0.bounds.contains($0.convert(laptop.panel.convertPoint(fromScreen: pointer), from: nil)) } ?? false), \(whoAsked)")
        let compared = services.clocks.localEntry.spokenTime
        await press(String(UnicodeScalar(NSRightArrowFunctionKey)!), code: 124, with: [.function, .numericPad])
        expect("and the arrows move the time", services.clocks.localEntry.spokenTime != compared, compared)
        await closed()

        await open()
        controller.toggle(.quick)
        await wait(1)
        expectInPlace("Search over the open panel", state.openDisplay ?? 1)
        await press("m", code: 46)
        await wait(0.2)
        expect("Search takes letters at once", services.quick.query == "m", services.quick.query)
        picture("search")
        await escape()
        expect("Escape clears Search first", isOpen && services.quick.query.isEmpty)
        await escape()
        expect("then closes it", !isOpen)
        await closed()

        pointer = Self.far
        controller.open()
        await wait(1)
        expect("opened from the menu it waits, with the keyboard", isOpen && laptop.panel.isKeyWindow)
        let other = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: 200, height: 100), styleMask: .titled, backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        other.orderFrontRegardless()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: laptop.panel)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        expect("another app coming forward closes it", !isOpen)
        other.close()
        await closed()
    }

    /// Things a reviewer found or suspected.
    func mishaps() async {
        await open()
        let result = CGPoint(x: Self.laptop.axis + 60, y: 800)
        controller.close()
        await wait(0.1)
        await click(result, in: laptop.panel)
        expect("second click of a double click does not open it again", !isOpen)
        await closed()

        services.preferences.values.prompterOptions.hidesFromScreenSharing = true
        // More than once, because macOS hides the same window only the first time.
        for round in 1...3 {
            await open { $0.solo = .prompter }
            expect("a script is kept out of recordings, opening \(round)", !isRecorded)
            controller.close()
            await wait(0.15)
            expect("also while it fades", !isRecorded)
            await wait(1)
            expect("and not afterwards", isRecorded)
            expectInPlace("in the same place")
        }

        await open { $0.tall = .quick }
        await swipe(dx: -80, dy: 0)
        expect("a sideways swipe stays in Search", state.tall == .quick)
        if let editor = laptop.panel.firstResponder as? NSTextView {
            editor.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            await escape()
            expect("Escape while composing Japanese stays in Search", isOpen && state.tall == .quick)
            editor.unmarkText()
        } else { expect("Search has a text field", false) }
        services.quick.query = ""
        await closed()

        controller.fill([1])
        controller.show(on: laptop)
        await wait(0.3)
        controller.show(on: island(2))
        await wait(1)
        expect("moving on to another display hides it over the film", !laptop.panel.isVisible)
        controller.close()
        controller.fill([])
        await closed()

        let camera = CGPoint(x: Self.laptop.axis, y: 945)
        await open()
        pointer = camera
        controller.close()
        laptop.panel.contentView!.mouseExited(with: NSEvent())
        enter(camera)
        await wait(0.4)
        expect("Escape with the pointer resting on the camera keeps it closed", !isOpen)
        await closed()

        await open()
        state.holds = 1
        controller.close()
        await wait(0.1)
        controller.show(on: laptop)
        state.holds = 2
        state.holds = 1
        await wait(0.4)
        pointer = Self.far
        await wait(0.8)
        expect("a menu opened right after reopening keeps the panel", isOpen)
        state.holds = 0
        await wait(0.6)
        expect("and lets go of it afterwards", !isOpen)
        await closed()
    }

    private func closedForms() async {
        let calm = laptop.panel.frame.width
        services.hud.show(LimitAlert(tool: .claude, reason: .runsOut, remaining: 0.12).event, for: 1)
        await wait(0.1)
        // The window keeps the room of the bubble until that has faded.
        let alert = services.layout(at: laptop.place).windowFrame(on: Self.laptop), wide = alert.width
        expect("an alert widens the closed island", wide > calm && laptop.panel.frame.contains(alert), "\(calm), \(laptop.panel.frame), \(alert)")
        picture("alert")
        await wait(1.8)
        expectInPlace("and it goes back")
        expect("narrower than the alert", laptop.panel.frame.width < wide)
        services.preferences.values.keepsRightSideFree = true
        await wait(1)
        expectInPlace("room for menu bar icons")
        expect("nothing right of the camera", laptop.panel.frame.maxX <= Self.laptop.housing!.maxX + 8, "\(laptop.panel.frame.maxX)")
        picture("one-sided")
        services.preferences.values.keepsRightSideFree = false

        services.calendar.showDemoCall(minutesLate: -1)
        services.preferences.values.compactOrder = [.calendar, .timer]
        await wait(1)
        let join = services.layout(at: laptop.place).joinFrame(on: Self.laptop)
        expect("a call offers Join", join != nil)
        picture("join")
        if let join {
            let middle = CGPoint(x: join.midX, y: join.midY)
            enter(middle)
            await wait(0.5)
            expect("resting on Join opens nothing", !isOpen)
            await click(middle, in: laptop.panel)
            expect("Join opens the link and not the panel", opened.map(\.host) == ["meet.google.com"] && !isOpen, "\(opened)")
            leave()
        }
        services.preferences.values.compactOrder = [.timer, .calendar]
        await wait(1)
    }

    /// Posted on the centres of this process, so no other app hears them.
    private func theMac() async {
        let workspace = NSWorkspace.shared.notificationCenter
        for (away, back) in [(NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification), (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
                             (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)] {
            await open()
            workspace.post(name: away, object: nil)
            let isClosed = !isOpen
            workspace.post(name: back, object: nil)
            await wait(1)
            expect("\(away.rawValue) closes", isClosed && !controller.isWatching)
            expectInPlace("back in place after \(back.rawValue)")
        }
        let changed = { NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp) }
        controller.show(on: island(2))
        await wait(0.5)
        expect("opens on the other display", state.openDisplay == 2 && island(2).panel.frame.height > 100 && laptop.panel.frame.height < 50)
        picture("other-display", of: island(2).panel)
        displays = [Self.laptop]
        changed()
        await wait(1)
        expect("unplugged while open", !isOpen && controller.islands.count == 1)
        displays = [Self.laptop, Self.monitor]
        changed()
        controller.fill([2])
        controller.show(on: island(2))
        await wait(0.5)
        let gone = island(2).panel
        displays = [Self.laptop]
        changed()
        controller.fill([])
        await wait(1)
        expect("unplugged while open over a full screen app, it does not come back", !gone.isVisible)
        displays = []
        changed()
        displays = [NotchDisplay(id: 1, frame: CGRect(x: -20000, y: 0, width: 1280, height: 800)), Self.monitor]
        changed()
        await wait(1)
        expectInPlace("no display for a moment, then another resolution")
        expectInPlace("and plugged in again", 2)
        displays = [Self.laptop, Self.monitor]
        changed()
        controller.fill([1])
        await wait(0.1)
        expect("hidden in fullscreen on one display", !laptop.panel.isVisible && island(2).panel.isVisible)
        controller.show(on: laptop)
        await wait(0.6)
        expect("opened there on purpose", laptop.panel.isVisible && isOpen)
        controller.close()
        await wait(1)
        expect("and hidden again", !laptop.panel.isVisible)
        await fullscreen()
        controller.fill([])
        await wait(0.1)
        expectInPlace("back at once afterwards")
    }

    /// Only this: `livecheck <folder> fullscreen`.
    func fullscreen() async {
        var isBusy = false
        controller.alerts.isBusy = { _ in isBusy }
        controller.fill([1])
        await wait(0.1)
        expect("hidden without a call or a timer", !laptop.panel.isVisible)
        services.timer.showDemoEnd(of: .focus(minutes: 25))
        expect("comes back for a timer that ended", await until { laptop.panel.isVisible } != nil && laptop.panel.collectionBehavior.contains(.fullScreenAuxiliary))
        await wait(1)
        expectInPlace("as large as what it shows")
        expect("without the keyboard", !laptop.panel.isKeyWindow && !isOpen)
        picture("fullscreen-timer")
        isBusy = true
        await wait(1.5)
        expect("gone when a film starts", !laptop.panel.isVisible)
        isBusy = false
        await wait(1.5)
        expect("back when it is over", laptop.panel.isVisible)
        if let button = services.layout(at: laptop.place).joinFrame(on: Self.laptop) { await click(CGPoint(x: button.midX, y: button.midY), in: laptop.panel) }
        await wait(0.5)
        expect("Dismiss puts it away, opens nothing and leaves the keyboard", !laptop.panel.isVisible && !isOpen && !laptop.panel.isKeyWindow && services.timer.countdown.phase == .idle)
        controller.fill([])
        await wait(0.5)
        expectInPlace("back to normal out of full screen")
        controller.alerts.isBusy = DisplayUse.isBusy
    }

    private func settings() async {
        // An ordinary window could come to the front of somebody at the Mac.
        if nobodyTypes { await settingsPages() } else { print("  skip  the Settings window, the screen is not locked") }

        let changes: [(String, (inout PreferenceValues) -> Void)] = [
            ("notch height", { $0.notchHeightAdjustment = 6 }), ("flat height", { $0.flatHeight = 40 }), ("calm motion", { $0.calmMotion = true }),
            ("hover", { $0.opensOnHover = false }), ("hover delay", { $0.hoverDelay = 0.8 }), ("fullscreen", { $0.hidesInFullscreen = false }),
            ("while closed", { $0.compactOrder = [.clocks] }), ("one side", { $0.keepsRightSideFree = true }), ("header", { $0.pinned = [.notes, .timer, .weather] }),
            ("a page more", { $0.pages.append(Page(left: .notes, right: .clocks)) }), ("the page on screen gone", { $0.pages.removeFirst() }),
            ("one page left", { $0.pages = [$0.pages[0]] }), ("main display", { $0.display = .main }), ("notch display", { $0.display = .notch }), ("every display", { $0.display = .every }),
            ("other letters", { $0.appearanceOptions.letters = .standard }), ("floating", { $0.appearanceOptions.outline = .floating }),
            ("everything back", { $0 = PreferenceValues(); $0.display = .every }),
        ]
        await open { $0.pageIndex = 3 }
        for (name, change) in changes {
            pointer = CGPoint(x: Self.laptop.axis, y: 900)
            change(&services.preferences.values)
            await wait(1)
            expect("still open after: \(name)", isOpen)
            expectInPlace("in place after: \(name)")
            if controller.islands[2] != nil { expectInPlace("and on the other display", 2) }
        }
        picture("after-settings")
        await closed()
        expectInPlace("closed after all of it")
    }

    private func settingsPages() async {
        let navigation = SettingsNavigation()
        let window = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: 760, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(services: services, navigation: navigation))
        window.orderFrontRegardless()
        for section in SettingsSection.main + ActivityID.allCases.map(SettingsSection.component) {
            navigation.section = section
            await wait(0.05)
        }
        // What is on each page is for SettingsCompletenessTests.
        expect("every settings page shows", window.isVisible)
        navigation.section = .general
        await wait(0.3)
        picture("settings", of: window)
        window.close()
    }
}
