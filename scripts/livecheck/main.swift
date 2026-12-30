// Runs the real notch and settings windows with sample data, far outside every display. See scripts/livecheck.sh.
import AppKit
import SwiftUI
@testable import JPYKit

let arguments = CommandLine.arguments
let folder = URL(fileURLWithPath: arguments[1]), mode = arguments[2]

/// Clicks on Join and links end here instead of in a browser.
nonisolated(unsafe) var opened: [URL] = []
func keepLinksInside() {
    let block: @convention(block) (NSWorkspace, NSURL) -> Bool = { _, url in opened.append(url as URL); return true }
    method_setImplementation(class_getInstanceMethod(NSWorkspace.self, NSSelectorFromString("openURL:"))!, imp_implementationWithBlock(block))
    NSWorkspace.shared.open(URL(string: "check:")!)
    guard opened.count == 1 else { fatalError("Links would leave the process") }
    opened = []
}

/// A locked Mac gives the keyboard to no window. This remembers which panel asked for it, so the rest of the app behaves as if it had got it.
nonisolated(unsafe) weak var keyPanel: NSWindow?
func pretendKeyboard() {
    let ask: @convention(block) (NSWindow) -> Void = { window in
        guard window !== keyPanel else { return }
        keyPanel = window
        window.becomeKey()
    }
    let has: @convention(block) (NSWindow) -> Bool = { $0 === keyPanel }
    let leave: @convention(block) (NSWindow, Any?) -> Void = { window, _ in
        if window === keyPanel { keyPanel = nil; window.resignKey() }
        window.order(.out, relativeTo: 0)
    }
    for (name, block) in [("makeKeyWindow", ask as Any), ("isKeyWindow", has as Any), ("orderOut:", leave as Any)] {
        let selector = NSSelectorFromString(name), method = class_getInstanceMethod(NSWindow.self, selector)!
        class_addMethod(NotchPanel.self, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }
}

/// Only then can no keystroke meant for another app end up here.
var isLocked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

@MainActor
final class Check {
    static let laptop = NotchDisplay(id: 1, frame: CGRect(x: -20000, y: 0, width: 1470, height: 956), housing: CGRect(x: -19354, y: 924, width: 179, height: 32))
    static let monitor = NotchDisplay(id: 2, frame: CGRect(x: -18530, y: -200, width: 2560, height: 1440))
    static let far = CGPoint(x: -19000, y: 300)

    let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
    var displays = [laptop, monitor]
    var pointer = far
    var isPressed = false
    var asked: [SettingsSection] = []
    var failures = 0
    var pictures = 0
    let wasAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
    lazy var controller = NotchController(services: services, connected: { [unowned self] in displays },
                                          pointer: Pointer(location: { [unowned self] in pointer }, isPressed: { [unowned self] in isPressed }, hasJustDropped: { false }),
                                          openSettings: { [unowned self] in asked.append($0) })

    var state: NotchState { services.state }
    var isOpen: Bool { state.phase == .open }
    func island(_ id: CGDirectDisplayID) -> Island { controller.islands[id]! }
    var laptop: Island { island(1) }

    // MARK: Reading

    func expect(_ name: String, _ passed: Bool, _ detail: @autoclosure () -> String = "") {
        if !passed { failures += 1 }
        print(passed ? "  ok    \(name)" : "  FAIL  \(name) \(detail())")
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() || (wasAsleep && CGDisplayIsAsleep(CGMainDisplayID()) == 0) {
            print("STOP: took the focus or woke the screen")
            exit(3)
        }
    }

    func expectInPlace(_ name: String, _ id: CGDirectDisplayID = 1) {
        let island = island(id), wanted = services.layout(at: island.place).windowFrame(on: island.display)
        expect(name, island.panel.frame == wanted && island.panel.isVisible, "is \(island.panel.frame), wanted \(wanted), visible \(island.panel.isVisible)")
    }

    func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    func until(_ limit: Double = 2, _ done: () -> Bool) async -> Double? {
        let start = CACurrentMediaTime()
        while CACurrentMediaTime() - start < limit {
            if done() { return CACurrentMediaTime() - start }
            await wait(0.005)
        }
        return nil
    }

    func picture(_ name: String, of window: NSWindow? = nil) {
        guard let view = (window ?? laptop.panel).contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        pictures += 1
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: String(format: "%02d-%@.png", pictures, name)))
    }

    /// Everything as sample data except Countdowns, whose form needs the real model. It has an empty home folder.
    func fill() {
        ActivityID.allCases.filter { $0 != .countdown }.forEach { services.model(for: $0).loadDemo() }
        services.quick.loadDemo()
        services.hardware.loadDemo()
    }

    /// Asked of the window server, because the window itself keeps saying it is hidden.
    var isRecorded: Bool {
        let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(laptop.panel.windowNumber)) as? [[CFString: Any]]
        return info?.first?[kCGWindowSharingState] as? Int != 0
    }

    var visible: [String] { NSApp.windows.filter(\.isVisible).map { "\(type(of: $0)) \($0.frame)" } }

    // MARK: Acting, only on windows of this process

    func enter(_ point: CGPoint, _ id: CGDirectDisplayID = 1) {
        pointer = point
        let panel = island(id).panel
        let event = NSEvent.enterExitEvent(with: .mouseEntered, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: panel.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        panel.contentView!.mouseEntered(with: event)
    }

    func leave(_ id: CGDirectDisplayID = 1) {
        pointer = Self.far
        let panel = island(id).panel
        panel.contentView!.mouseExited(with: NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                   windowNumber: panel.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!)
    }

    func click(_ point: CGPoint, in panel: NSWindow) async {
        pointer = point
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            // Posted ones get the place of the real pointer.
            NSApp.sendEvent(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!)
            await wait(0.03)
        }
        await wait(0.08)
    }

    func press(_ characters: String, code: UInt16) async {
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: laptop.panel.windowNumber,
                             context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        }
        // Escape goes the whole way. The application drops letters for a window that only pretends to have the keyboard.
        if code == 53 {
            NSApp.postEvent(event(.keyDown), atStart: false)
            NSApp.postEvent(event(.keyUp), atStart: false)
        } else {
            laptop.panel.sendEvent(event(.keyDown))
            laptop.panel.sendEvent(event(.keyUp))
        }
        await wait(0.08)
    }
    func escape() async { await press("\u{1b}", code: 53) }

    /// Made and kept in this process. The fields name the window, as the window server would.
    func swipe(dx: Double, dy: Double) async {
        for (phase, share) in [(1, 0.0), (2, 0.5), (2, 0.5), (4, 0)] {
            let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 0, wheel3: 0)!
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase))
            event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: -dy * share)
            event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: -dx * share)
            for field in [51, 91, 92] { event.setIntegerValueField(CGEventField(rawValue: UInt32(field))!, value: Int64(laptop.panel.windowNumber)) }
            NSApp.postEvent(NSEvent(cgEvent: event)!, atStart: false)
            await wait(0.02)
        }
        await wait(0.05)
    }

    /// Finds a control the way VoiceOver does.
    func find(_ label: String, in window: NSWindow? = nil) -> CGPoint? {
        func search(_ element: AnyObject, _ depth: Int) -> CGRect? {
            guard depth < 40 else { return nil }
            if (element.accessibilityLabel?() ?? nil) == label, let frame = element.accessibilityFrame?(), frame.width > 0 { return frame }
            return ((element.accessibilityChildren?() ?? nil) ?? []).lazy.compactMap { search($0 as AnyObject, depth + 1) }.first
        }
        return search((window ?? laptop.panel).contentView!, 0).map { CGPoint(x: $0.midX, y: $0.midY) }
    }

    func open(_ configure: (NotchState) -> Void = { _ in }) async {
        controller.close()
        pointer = CGPoint(x: Self.laptop.axis, y: 900)
        controller.show(on: laptop)
        configure(state)
        await wait(1)
    }

    func closed() async {
        controller.close()
        leave()
        await wait(1)
    }
}

// MARK: What it does

extension Check {
    func behave() async {
        NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
        fill()
        services.preferences.values.display = .every
        services.preferences.values.compactOrder = [.timer, .calendar]
        controller.start()
        await wait(1)
        let windows = visible.count
        expectInPlace("closed on the notch")
        expectInPlace("closed on the other display", 2)
        picture("closed")
        await hover()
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
        expect("hover opens after its delay", took > 0.11 && took < 0.25, "\(took)")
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
            expect("tab \(label), first click, no keyboard", state.pageIndex == index && !laptop.panel.isKeyWindow)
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
        await click(CGPoint(x: Self.laptop.axis, y: 940), in: laptop.panel)
        expect("a click opens the page with the timer it shows", isOpen && state.pageIndex == 1, "page \(state.pageIndex)")
        await closed()
        await swipe(dx: 0, dy: 60)
        expect("swipe down opens", isOpen)
        await closed()
    }

    private func keyboard() async {
        guard isLocked else { return print("  skip  keyboard, the screen is not locked") }
        pretendKeyboard()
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
        await escape()
        expect("Escape closes and gives the keyboard back", !isOpen && !laptop.panel.isKeyWindow)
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
        await open { $0.solo = .prompter }
        expect("a script is kept out of recordings", !isRecorded)
        controller.close()
        await wait(0.15)
        expect("also while it fades", !isRecorded)
        await wait(1)
        expect("and not afterwards", isRecorded)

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
        services.hud.show(LimitAlert(tool: .claude, reason: .runsOut, remaining: 0.12).event, for: 1)
        await wait(0.1)
        let wide = laptop.panel.frame.width
        expect("an alert widens the closed island", services.layout(at: laptop.place).windowFrame(on: Self.laptop).width == wide)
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
        controller.fill([])
        await wait(0.1)
        expectInPlace("back at once afterwards")
    }

    private func settings() async {
        let navigation = SettingsNavigation()
        let window = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: 760, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(services: services, navigation: navigation))
        window.orderFrontRegardless()
        for section in SettingsSection.main + ActivityID.allCases.map(SettingsSection.component) {
            navigation.section = section
            await wait(0.05)
        }
        expect("every settings page shows", window.isVisible)
        navigation.section = .general
        await wait(0.3)
        picture("settings", of: window)

        let changes: [(String, (inout PreferenceValues) -> Void)] = [
            ("notch height", { $0.notchHeightAdjustment = 6 }), ("flat height", { $0.flatHeight = 40 }), ("calm motion", { $0.calmMotion = true }),
            ("hover", { $0.opensOnHover = false }), ("hover delay", { $0.hoverDelay = 0.8 }), ("fullscreen", { $0.hidesInFullscreen = false }),
            ("while closed", { $0.compactOrder = [.clocks] }), ("one side", { $0.keepsRightSideFree = true }), ("header", { $0.pinned = [.notes, .timer, .weather] }),
            ("a page more", { $0.pages.append(Page(left: .notes, right: .clocks)) }), ("the page on screen gone", { $0.pages.removeFirst() }),
            ("one page left", { $0.pages = [$0.pages[0]] }), ("main display", { $0.display = .main }), ("notch display", { $0.display = .notch }), ("every display", { $0.display = .every }),
            ("everything back", { $0 = PreferenceValues(); $0.display = .every }),
        ]
        await open { $0.pageIndex = 3 }
        for (name, change) in changes {
            pointer = CGPoint(x: Self.laptop.axis, y: 900)
            change(&services.preferences.values)
            await wait(1)
            expect("still open after: \(name)", isOpen)
            expectInPlace("in place after: \(name)")
        }
        picture("after-settings")
        window.close()
        await closed()
        expectInPlace("closed after all of it")
    }
}

// MARK: What it costs

func usage() -> (cpu: Double, wakeups: UInt64, megabytes: Double) {
    var info = rusage_info_v4()
    withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { _ = proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    let ticks = Double(info.ri_user_time + info.ri_system_time) * Double(base.numer) / Double(base.denom)
    return (ticks / 1e9, info.ri_pkg_idle_wkups + info.ri_interrupt_wkups, Double(info.ri_phys_footprint) / 1_048_576)
}

extension Check {
    func idle(_ what: String, seconds: Double = 60) async {
        services.preferences.values.compactOrder = []
        switch what {
        case "clocks": services.preferences.values.compactOrder = [.clocks]; services.clocks.start()
        case "timer": services.preferences.values.compactOrder = [.timer]; services.timer.startTimer()
        case "open": fill()
        default: break
        }
        controller.start()
        if what == "open" { await open() }
        await wait(5)
        let before = usage()
        await wait(seconds)
        let after = usage()
        print(String(format: "%@: %.3f%% CPU, %.1f wakeups a second, %.1f MB, shows \"%@\"", what, (after.cpu - before.cpu) / seconds * 100,
                     Double(after.wakeups - before.wakeups) / seconds, after.megabytes, services.compactItems.map(\.text).joined(separator: " ")))
    }

    func rounds() async {
        fill()
        controller.start()
        await wait(1)
        for round in 1...200 {
            controller.show(on: laptop)
            state.pageIndex = round % services.preferences.values.pages.count
            await wait(0.12)
            controller.close()
            await wait(0.08)
            if [20, 50, 100, 200].contains(round) {
                await wait(2)
                print(String(format: "memory after %d rounds: %.1f MB, %d windows", round, usage().megabytes, visible.count))
            }
        }
    }

    /// The time the main thread is busy between two rests of the run loop. A covered window gets no display frames, so this is work, not frame rate.
    func opening() async {
        fill()
        controller.start()
        await wait(1)
        var passes: [Double] = [], woke = 0.0
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.allActivities.rawValue, true, Int.max) { _, activity in
            if activity == .afterWaiting { woke = CACurrentMediaTime() }
            if activity == .beforeWaiting, woke > 0 { passes.append((CACurrentMediaTime() - woke) * 1000) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        var firsts: [Double] = [], rest: [Double] = []
        for _ in 0..<30 {
            passes = []
            controller.show(on: laptop)
            await wait(0.5)
            let sorted = passes.sorted(by: >)
            firsts.append(sorted.first ?? 0)
            rest += sorted.dropFirst()
            controller.close()
            await wait(0.6)
        }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        firsts.sort(); rest.sort()
        print(String(format: "opening, 30 times: longest pass median %.1f ms, worst %.1f ms. Other passes: %d a time, median %.2f ms, 95%% under %.1f ms",
                     firsts[15], firsts[29], rest.count / 30, rest[rest.count / 2], rest[rest.count * 95 / 100]))
    }
}

NSApplication.shared.setActivationPolicy(.accessory)
keepLinksInside()
// Quits whatever happens, also with a stuck main thread.
DispatchQueue.global().asyncAfter(deadline: .now() + 150) { print("STOP: took too long"); exit(4) }
setvbuf(stdout, nil, _IOLBF, 0)
MainActor.assumeIsolated {
    let check = Check()
    Task { @MainActor in
        switch mode {
        case "behave": await check.behave()
        case "mishaps":
            check.fill()
            check.services.preferences.values.display = .every
            check.controller.start()
            await check.wait(1)
            pretendKeyboard()
            await check.mishaps()
        case "rounds": await check.rounds()
        case "opening": await check.opening()
        default: await check.idle(mode)
        }
        check.controller.close()
        if mode == "behave" { print(check.failures == 0 ? "All good" : "\(check.failures) failed") }
        exit(check.failures == 0 ? 0 : 1)
    }
    NSApp.run()
}
