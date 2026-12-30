import AppKit
import Carbon.HIToolbox

/// Escape while another app has the keyboard. macOS takes it back by itself when the process ends, however that happens.
@MainActor
final class EscapeKey {
    /// Its own mark, so the shortcuts people record are never mixed up with this.
    private static let id = EventHotKeyID(signature: 0x6A70_6573, id: 9101)
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var press: () -> Void = {}
    /// Off where a check runs beside somebody who types.
    private let isAllowed: Bool

    nonisolated init(isAllowed: Bool = true) { self.isAllowed = isAllowed }

    var isTaken: Bool { reference != nil }

    func take(_ wants: Bool) {
        guard isAllowed, wants != isTaken else { return }
        if let reference {
            UnregisterEventHotKey(reference)
            self.reference = nil
        } else {
            install()
            RegisterEventHotKey(UInt32(kVK_Escape), 0, Self.id, GetApplicationEventTarget(), 0, &reference)
        }
    }

    private func install() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == EscapeKey.id.signature, let context else { return OSStatus(eventNotHandledErr) }
            let key = Unmanaged<EscapeKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { key.press() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
