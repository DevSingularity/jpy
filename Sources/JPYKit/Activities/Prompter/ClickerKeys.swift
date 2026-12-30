import AppKit
import Carbon.HIToolbox

/// Page Up and Page Down, the two keys every presentation clicker sends. Taken only while a script is on screen.
@MainActor
final class ClickerKeys {
    enum Key: UInt32, CaseIterable {
        case next = 9001, back
        var code: Int { self == .next ? kVK_PageDown : kVK_PageUp }
    }

    /// Its own mark, so the shortcuts people record are never mixed up with these.
    private static let signature: OSType = 0x6A70_636B
    private var references: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var watch: ChoiceWatch<Bool>?
    private let press: (Key) -> Void

    init(wants: @escaping @MainActor () -> Bool, press: @escaping (Key) -> Void) {
        self.press = press
        watch = ChoiceWatch(wants) { [weak self] in self?.listen($0) }
    }

    private func listen(_ wants: Bool) {
        references.forEach { UnregisterEventHotKey($0) }
        references = []
        guard wants else { return }
        install()
        references = Key.allCases.compactMap { key in
            var reference: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key.code), 0, EventHotKeyID(signature: Self.signature, id: key.rawValue), GetApplicationEventTarget(), 0, &reference)
            return reference
        }
    }

    private func install() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == ClickerKeys.signature, let key = Key(rawValue: id.id), let context else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<ClickerKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { keys.press(key) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
}
