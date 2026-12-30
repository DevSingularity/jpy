import AppKit
import Carbon.HIToolbox

/// Escape while another app has the keyboard. macOS takes it back by itself when the process ends, however that happens.
@MainActor
final class EscapeKey {
    var press: () -> Void = {}
    /// Off where a check runs beside somebody who types.
    private let isAllowed: Bool
    private let code: Int
    private var grip: Grip?

    nonisolated init(isAllowed: Bool = true, code: Int = kVK_Escape) { (self.isAllowed, self.code) = (isAllowed, code) }

    deinit {
        guard let grip else { return }
        if Thread.isMainThread { MainActor.assumeIsolated(grip.end) } else { Task { @MainActor in grip.end() } }
    }

    var isTaken: Bool { grip != nil }

    func take(_ wants: Bool) {
        guard isAllowed, wants != isTaken else { return }
        grip?.end()
        grip = wants ? Grip(code: code) { [weak self] in self?.press() } : nil
    }
}

/// The key and its handler, from taking it to giving it back. macOS holds it for as long as it can call it.
@MainActor
private final class Grip {
    /// Its own mark, so the shortcuts people record are never mixed up with this.
    private static let id = EventHotKeyID(signature: 0x6A70_6573, id: 9101)
    private let press: () -> Void
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// nil when macOS refuses, so nothing is left behind.
    init?(code: Int, press: @escaping () -> Void) {
        self.press = press
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let held = Unmanaged.passRetained(self)
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == Grip.id.signature, let context else { return OSStatus(eventNotHandledErr) }
            let grip = Unmanaged<Grip>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { grip.press() }
            return noErr
        }, 1, &type, held.toOpaque(), &handler)
        RegisterEventHotKey(UInt32(code), 0, Self.id, GetApplicationEventTarget(), 0, &key)
        guard handler != nil, key != nil else { end(); return nil }
    }

    func end() {
        key.map { _ = UnregisterEventHotKey($0) }
        handler.map { _ = RemoveEventHandler($0) }
        (key, handler) = (nil, nil)
        Unmanaged.passUnretained(self).release()
    }
}
