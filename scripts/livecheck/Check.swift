import AppKit
import SwiftUI
@testable import JPYKit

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
    // The real one works on a runner.
    guard !isRunner else { return rememberWhoAsks() }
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
        for panel in [NotchPanel.self, StandalonePanel.self] { class_addMethod(panel, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method)) }
    }
}

/// What made a panel take the keyboard, for the message of a failure.
nonisolated(unsafe) var whoAsked = "nobody asked"
private func rememberWhoAsks() {
    NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: nil) { note in
        whoAsked = "\(type(of: note.object!)) after " + Thread.callStackSymbols.dropFirst(4).prefix(24).map { $0.split(separator: " ", maxSplits: 3).last.map(String.init) ?? "" }.joined(separator: " < ")
    }
}

/// A shared machine without a person, and slow.
let isRunner = ProcessInfo.processInfo.environment["CI"] != nil

/// Only then can no keystroke meant for another app end up here.
var nobodyTypes: Bool { isRunner || (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

@MainActor
final class Check {
    static let laptop = NotchDisplay(id: 1, frame: CGRect(x: -20000, y: 0, width: 1470, height: 956), housing: CGRect(x: -19354, y: 924, width: 179, height: 32))
    static let monitor = NotchDisplay(id: 2, frame: CGRect(x: -18530, y: -200, width: 2560, height: 1440))
    static let far = CGPoint(x: -19000, y: 300)

    let services: Services
    /// Stands in for the Mac's clipboard where the components really work.
    let pasteboard: NSPasteboard
    var displays = [laptop, monitor]
    var pointer = far
    var isPressed = false
    var asked: [SettingsSection] = []
    var failures = 0
    var pictures = 0
    let wasAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
    /// Taken for real only where nobody types.
    let escapeKey = EscapeKey(isAllowed: nobodyTypes)
    lazy var controller = NotchController(services: services, connected: { [unowned self] in displays },
                                          pointer: Pointer(location: { [unowned self] in pointer }, isPressed: { [unowned self] in isPressed }, hasJustDropped: { false }), escapeKey: escapeKey,
                                          openSettings: { [unowned self] in asked.append($0) })

    init(isReal: Bool = false) {
        (services, pasteboard) = isReal ? realServices() : (Services(preferences: Preferences(defaults: nil), isDemo: true), .withUniqueName())
    }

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
        let isCurrent = island.place.metrics == island.display.metrics(services.preferences.values)
        expect(name, island.panel.frame == wanted && island.panel.isVisible && isCurrent, "follows the choices \(isCurrent), is \(island.panel.frame), wanted \(wanted), visible \(island.panel.isVisible)")
    }

    /// The long waits let things settle, so a slow machine gets more. The short ones hit a moment on purpose.
    func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(isRunner && seconds >= 0.5 ? seconds * 2 : seconds)) }

    func until(_ limit: Double = isRunner ? 10 : 2, _ done: () -> Bool) async -> Double? {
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

    var isRecorded: Bool { isRecorded(laptop.panel) }

    /// Asked of the window server, because the window itself keeps saying it is hidden.
    func isRecorded(_ window: NSWindow) -> Bool {
        let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber)) as? [[CFString: Any]]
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
        // AppKit asks this on every click, by a way the stand-in for the keyboard does not see.
        let hit = panel.contentView!.superview!.hitTest(panel.convertPoint(fromScreen: point))
        if panel is NotchPanel, hit?.needsPanelToBecomeKey == true { panel.makeKey() }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            // Posted ones get the place of the real pointer.
            NSApp.sendEvent(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!)
            await wait(0.03)
        }
        await wait(0.08)
    }

    func press(_ characters: String, code: UInt16, with flags: NSEvent.ModifierFlags = [], in window: NSWindow? = nil) async {
        let window = window ?? laptop.panel
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                             context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        }
        // Escape goes the whole way. The application drops letters for a window that only pretends to have the keyboard.
        if code == 53, window is NotchPanel {
            NSApp.postEvent(event(.keyDown), atStart: false)
            NSApp.postEvent(event(.keyUp), atStart: false)
        } else if flags.contains(.command) {
            _ = window.performKeyEquivalent(with: event(.keyDown))
        } else {
            window.sendEvent(event(.keyDown))
            window.sendEvent(event(.keyUp))
        }
        await wait(0.08)
    }
    func escape(in window: NSWindow? = nil) async { await press("\u{1b}", code: 53, in: window) }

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
