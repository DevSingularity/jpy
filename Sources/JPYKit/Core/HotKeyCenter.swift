import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts. Carbon still offers the only API that needs no permission.
@MainActor
final class HotKeyCenter {
    enum Action: Hashable, CaseIterable {
        case quick, clipboard, pasteNext, window(WindowAction), capture(CaptureAction), component(ActivityID), act(GlobalAction)

        static let allCases: [Action] = [.quick, .clipboard, .pasteNext] + GlobalAction.allCases.map(Action.act) + WindowAction.allCases.map(Action.window)
            + CaptureAction.allCases.map(Action.capture) + ActivityID.allCases.map(Action.component)

        var id: UInt32 { UInt32(Self.allCases.firstIndex(of: self)!) + 1 }

        init?(id: UInt32) {
            guard let action = Self.allCases.first(where: { $0.id == id }) else { return nil }
            self = action
        }
    }

    private var references: [Action: EventHotKeyRef] = [:]
    private var registered: [Action: HotKey] = [:]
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
            guard let context, let action = Action(id: id.id) else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { center.perform(action) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func set(_ key: HotKey?, for action: Action) {
        guard key == nil || registered[action] != key else { return }
        registered[action] = nil
        if let old = references.removeValue(forKey: action) { UnregisterEventHotKey(old) }
        unavailable.remove(action)
        guard let key else { return }
        var modifiers = 0
        if key.modifiers.contains(.command) { modifiers |= cmdKey }
        if key.modifiers.contains(.option) { modifiers |= optionKey }
        if key.modifiers.contains(.control) { modifiers |= controlKey }
        if key.modifiers.contains(.shift) { modifiers |= shiftKey }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(key.keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x6A707921, id: action.id),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
        if status == noErr {
            references[action] = reference
            registered[action] = key
        } else { unavailable.insert(action) }
    }
}
