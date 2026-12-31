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
    private var isWanted = false
    private var giveUp: Task<Void, Never>?

    nonisolated init(isAllowed: Bool = true, code: Int = kVK_Escape) { (self.isAllowed, self.code) = (isAllowed, code) }

    deinit {
        giveUp?.cancel()
        guard let grip else { return }
        if Thread.isMainThread { MainActor.assumeIsolated(grip.end) } else { Task { @MainActor in grip.end() } }
    }

    var isTaken: Bool { grip != nil }

    func take(_ wants: Bool) {
        guard isAllowed, wants != isWanted || wants && grip == nil else { return }
        isWanted = wants
        giveUp?.cancel()
        if wants {
            if grip == nil { grip = Grip(code: code) { [weak self] in self?.key(isDown: $0) } }
        } else if grip?.isDown == true {
            // Given back while it is held, the rest of the press would go to the app in front. Not for long, in case macOS never says it is up.
            giveUp = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { self?.letGo() }
            }
        } else {
            letGo()
        }
    }

    private func key(isDown: Bool) {
        if isWanted { if isDown { press() } } else if !isDown { letGo() }
    }

    private func letGo() {
        giveUp?.cancel()
        grip?.end()
        grip = nil
    }
}

/// The key and its handler, from taking it to giving it back. macOS holds it for as long as it can call it.
@MainActor
private final class Grip {
    /// Its own mark, so the shortcuts people record are never mixed up with this.
    private static let id = EventHotKeyID(signature: 0x6A70_6573, id: 9101)
    private let onKey: (_ isDown: Bool) -> Void
    private(set) var isDown = false
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// nil when macOS refuses, so nothing is left behind.
    init?(code: Int, onKey: @escaping (_ isDown: Bool) -> Void) {
        self.onKey = onKey
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        let held = Unmanaged.passRetained(self)
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == Grip.id.signature, let context else { return OSStatus(eventNotHandledErr) }
            let grip = Unmanaged<Grip>.fromOpaque(context).takeUnretainedValue()
            let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated {
                grip.isDown = isDown
                grip.onKey(isDown)
            }
            return noErr
        }, types.count, &types, held.toOpaque(), &handler)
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
