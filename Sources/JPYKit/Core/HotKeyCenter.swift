import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts. Carbon still offers the only API that needs no permission.
@MainActor
final class HotKeyCenter {
    enum Action: Hashable, CaseIterable {
        case quick, clipboard, pasteNext, window(WindowAction), capture(CaptureAction), component(ActivityID), act(GlobalAction)
        /// A result of Search, by its identifier.
        case result(String)

        /// Without the results of Search, which differ for each person.
        static let allCases: [Action] = [.quick, .clipboard, .pasteNext] + GlobalAction.allCases.map(Action.act) + WindowAction.allCases.map(Action.window)
            + CaptureAction.allCases.map(Action.capture) + ActivityID.allCases.map(Action.component)

    }

    /// What macOS hands back when keys are pressed. Results get theirs when they are first registered.
    struct Numbers {
        private var all = Action.allCases

        mutating func number(of action: Action) -> UInt32 {
            if !all.contains(action) { all.append(action) }
            return UInt32(all.firstIndex(of: action)!) + 1
        }

        func action(_ number: UInt32) -> Action? { number > 0 && number <= all.count ? all[Int(number) - 1] : nil }
    }

    private var numbers = Numbers()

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
            guard let context else { return OSStatus(eventNotHandledErr) }
            let center = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated {
                guard let action = center.numbers.action(id.id) else { return OSStatus(eventNotHandledErr) }
                center.perform(action)
                return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Exactly these and no others. The old ones go first, so two actions can swap their keys.
    func set(_ keys: [Action: HotKey]) {
        for action in unavailable.union(registered.keys) where keys[action] != registered[action] { set(nil, for: action) }
        for (action, key) in keys { set(key, for: action) }
    }

    private func set(_ key: HotKey?, for action: Action) {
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
        let status = RegisterEventHotKey(UInt32(key.keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x6A707921, id: numbers.number(of: action)),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
        if status == noErr {
            references[action] = reference
            registered[action] = key
        } else { unavailable.insert(action) }
    }
}
