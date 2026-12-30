import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

/// Decides about one key event at a time. Knows nothing of the system, so all of it can be tested.
struct KeyGate {
    enum Verdict: Equatable {
        case hold, pass
        /// Lets go of a modifier that was down before the lock.
        case passWith(CGEventFlags)
    }

    /// Clicks and movements are not in it, so they never reach jpy.
    static let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, systemDefined]
    /// Volume, brightness and the other keys with a picture.
    static let systemDefined = CGEventType(rawValue: UInt32(NX_SYSDEFINED))!
    static var mask: CGEventMask { types.reduce(0) { $0 | CGEventMask(1) << $1.rawValue } }
    private static let modifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn]

    /// Down since before the lock. Without their release, the Mac would think they stay down.
    private var modifiersBefore: CGEventFlags
    /// Went down during the lock, so nobody waits for their release.
    private var held: Set<Int> = []

    init(modifiers: CGEventFlags) { modifiersBefore = modifiers.intersection(Self.modifiers) }

    mutating func key(_ code: Int, isDown: Bool, isRepeat: Bool = false) -> Verdict {
        guard isDown else { return held.remove(code) == nil ? .pass : .hold }
        // Return is still down when it started the lock, and the app in front waits for its release.
        if !isRepeat { held.insert(code) }
        return .hold
    }

    mutating func modifiers(_ now: CGEventFlags) -> Verdict {
        let left = modifiersBefore.intersection(now)
        guard left != modifiersBefore else { return .hold }
        modifiersBefore = left
        return .passWith(now.subtracting(Self.modifiers).union(left))
    }

    /// The key that turns the Mac off always works, and so do the buttons of a mouse, which come the same way.
    mutating func special(subtype: Int, data: Int) -> Verdict {
        let code = (data >> 16) & 0xffff, state = (data >> 8) & 0xff
        guard subtype == Int(NX_SUBTYPE_AUX_CONTROL_BUTTONS), code != Int(NX_POWER_KEY), state == 0x0a || state == 0x0b else { return .pass }
        return key(-1 - code, isDown: state == 0x0a, isRepeat: data & 1 != 0)
    }
}

/// Takes the keys before any app gets them. Needs Accessibility.
///
/// Nobody can be locked out: it lets every key through once the time is over, without help from the rest of jpy.
/// macOS turns it off when jpy does not answer, and it is gone with the process, also after a crash.
@MainActor
final class KeyboardTap: KeyBlocking {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var gate = KeyGate(modifiers: [])
    private var end = ContinuousClock.now
    private var onEnd: @MainActor () -> Void = {}

    nonisolated init() {}

    var isAllowed: Bool { AppAccess.system.reach == .everyApp }
    var isPasswordFieldActive: Bool { IsSecureEventInputEnabled() }
    func askForAccess() { AppAccess.system.request() }

    func block(until end: ContinuousClock.Instant, onEnd: @escaping @MainActor () -> Void) -> Bool {
        release()
        (self.end, self.onEnd) = (end, onEnd)
        gate = KeyGate(modifiers: CGEventSource.flagsState(.combinedSessionState))
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: KeyGate.mask, callback: { _, type, event, context in
            MainActor.assumeIsolated {
                guard let context else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<KeyboardTap>.fromOpaque(context).takeUnretainedValue()
                return tap.lets(type, event) ? Unmanaged.passUnretained(event) : nil
            }
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        (self.port, self.source) = (port, source)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func release() {
        if let port { CFMachPortInvalidate(port) }
        if let source { CFRunLoopSourceInvalidate(source) }
        (port, source, onEnd) = (nil, nil, {})
    }

    deinit {
        if let port { CFMachPortInvalidate(port) }
        if let source { CFRunLoopSourceInvalidate(source) }
    }

    /// Turned off by macOS, it stays off.
    private func lets(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard KeyGate.types.contains(type), ContinuousClock.now < end else {
            if let port { CGEvent.tapEnable(tap: port, enable: false) }
            // Not in the middle of its own callback.
            Task { [onEnd] in onEnd() }
            return true
        }
        switch verdict(type, event) {
        case .hold: return false
        case .pass: return true
        case .passWith(let flags):
            event.flags = flags
            return true
        }
    }

    private func verdict(_ type: CGEventType, _ event: CGEvent) -> KeyGate.Verdict {
        switch type {
        case .flagsChanged: return gate.modifiers(event.flags)
        case .keyDown, .keyUp:
            return gate.key(Int(event.getIntegerValueField(.keyboardEventKeycode)), isDown: type == .keyDown, isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        default:
            guard let special = NSEvent(cgEvent: event), special.type == .systemDefined else { return .pass }
            return gate.special(subtype: Int(special.subtype.rawValue), data: special.data1)
        }
    }
}
