import AppKit
import IOKit.hidsystem

struct MediaKey: Equatable {
    enum Key: Int, Hashable {
        case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
    }

    let key: Key
    let isDown: Bool
    let isRepeat: Bool

    init?(subtype: Int16, data: Int) {
        guard subtype == NX_SUBTYPE_AUX_CONTROL_BUTTONS,
              let key = Key(rawValue: (data >> 16) & 0xffff) else { return nil }
        let state = (data >> 8) & 0xff
        guard state == 0x0a || state == 0x0b else { return nil }
        self.key = key
        isDown = state == 0x0a
        isRepeat = data & 1 != 0
    }

    static func steppedLevel(_ level: Double, up: Bool, fine: Bool) -> Double {
        let divisions = fine ? 64.0 : 16.0
        let position = level * divisions
        let next = up ? floor(position + 0.0001) + 1 : ceil(position - 0.0001) - 1
        return min(max(next / divisions, 0), 1)
    }
}

@MainActor
final class MediaKeyTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var handledKeys: Set<MediaKey.Key> = []
    private let handle: (MediaKey.Key, Bool, CGPoint) -> Bool
    private let isEnabled: () -> Bool

    init?(isEnabled: @escaping () -> Bool, handle: @escaping (MediaKey.Key, Bool, CGPoint) -> Bool) {
        self.isEnabled = isEnabled
        self.handle = handle
        let eventMask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: eventMask, callback: { _, type, event, context in
            MainActor.assumeIsolated {
                guard let context else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<MediaKeyTap>.fromOpaque(context).takeUnretainedValue()
                return tap.consume(type, event) ? nil : Unmanaged.passUnretained(event)
            }
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return nil }
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    deinit {
        if let port { CFMachPortInvalidate(port) }
        if let source { CFRunLoopSourceInvalidate(source) }
    }

    private func consume(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard isEnabled() else { return false }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            handledKeys.removeAll()
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        guard type.rawValue == NSEvent.EventType.systemDefined.rawValue,
              let eventData = NSEvent(cgEvent: event), eventData.type == .systemDefined,
              let key = MediaKey(subtype: eventData.subtype.rawValue, data: eventData.data1) else { return false }
        if !key.isDown { return handledKeys.remove(key.key) != nil }
        if !key.isRepeat { handledKeys.remove(key.key) }
        if key.key == .mute && key.isRepeat { return handledKeys.contains(.mute) }
        let fine = event.flags.contains([.maskAlternate, .maskShift])
        guard handle(key.key, fine, event.location) else { return false }
        handledKeys.insert(key.key)
        return true
    }
}
