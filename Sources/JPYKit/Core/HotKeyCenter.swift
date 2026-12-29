import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts. Carbon still offers the only API that needs no permission.
@MainActor
final class HotKeyCenter {
    enum Action: UInt32, CaseIterable { case quick = 1, clipboard }

    private var references: [Action: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private let perform: (Action) -> Void
    /// Shortcuts another app owns exclusively. macOS does not report the others.
    private(set) var unavailable: Set<Action> = []

    init(perform: @escaping (Action) -> Void) {
        self.perform = perform
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard let context, let action = Action(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { center.perform(action) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func set(_ key: HotKey?, for action: Action) {
        if let old = references.removeValue(forKey: action) { UnregisterEventHotKey(old) }
        unavailable.remove(action)
        guard let key else { return }
        var modifiers = 0
        if key.modifiers.contains(.command) { modifiers |= cmdKey }
        if key.modifiers.contains(.option) { modifiers |= optionKey }
        if key.modifiers.contains(.control) { modifiers |= controlKey }
        if key.modifiers.contains(.shift) { modifiers |= shiftKey }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(key.keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x6A707921, id: action.rawValue),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
        if status == noErr { references[action] = reference } else { unavailable.insert(action) }
    }
}
