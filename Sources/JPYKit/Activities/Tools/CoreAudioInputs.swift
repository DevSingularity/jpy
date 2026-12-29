import CoreAudio
import Foundation

@MainActor
final class CoreAudioInputs: AudioInputs {
    private struct Listener {
        var object: AudioObjectID
        var address: AudioObjectPropertyAddress
        var block: AudioObjectPropertyListenerBlock
    }

    private var system: [Listener] = []
    private var device: [Listener] = []
    private var onChange: (@MainActor () -> Void)?

    nonisolated init() {}

    var current: (any InputDevice)? { CoreAudioInput.current }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        stopListening()
        self.onChange = onChange
        system = [add(AudioObjectID(kAudioObjectSystemObject), CoreAudioInput.defaultInput) { [weak self] in
            self?.followDevice()
            self?.onChange?()
        }].compactMap { $0 }
        followDevice()
    }

    func stopListening() {
        (system + device).forEach(remove)
        (system, device, onChange) = ([], [], nil)
    }

    private func followDevice() {
        device.forEach(remove)
        guard let input = CoreAudioInput.current else { return device = [] }
        device = input.controls.compactMap { address in
            add(input.object, address) { [weak self] in self?.onChange?() }
        }
    }

    private func add(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ action: @escaping @MainActor () -> Void) -> Listener? {
        var address = address
        let block: AudioObjectPropertyListenerBlock = { _, _ in MainActor.assumeIsolated(action) }
        guard AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr else { return nil }
        return Listener(object: object, address: address, block: block)
    }

    private func remove(_ listener: Listener) {
        var address = listener.address
        AudioObjectRemovePropertyListenerBlock(listener.object, &address, .main, listener.block)
    }
}

struct CoreAudioInput: InputDevice {
    let object: AudioObjectID

    static let defaultInput = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal,
                                                         mElement: kAudioObjectPropertyElementMain)

    static var current: CoreAudioInput? {
        let object: AudioObjectID? = read(AudioObjectID(kAudioObjectSystemObject), defaultInput, AudioObjectID(kAudioObjectUnknown))
        return object.flatMap { $0 == kAudioObjectUnknown ? nil : CoreAudioInput(object: $0) }
    }

    var id: String { text(kAudioDevicePropertyDeviceUID) ?? "\(object)" }
    var name: String { text(kAudioObjectPropertyName) ?? "Microphone" }

    var mute: Bool? {
        let values = settable(kAudioDevicePropertyMute).compactMap { Self.read(object, $0, UInt32(0)) }
        return values.isEmpty ? nil : values.allSatisfy { $0 != 0 }
    }

    var volume: Float? { settable(kAudioDevicePropertyVolumeScalar).compactMap { Self.read(object, $0, Float32(0)) }.max() }

    func setMute(_ muted: Bool) { settable(kAudioDevicePropertyMute).forEach { write(UInt32(muted ? 1 : 0), to: $0) } }
    func setVolume(_ volume: Float) { settable(kAudioDevicePropertyVolumeScalar).forEach { write(volume, to: $0) } }

    var controls: [AudioObjectPropertyAddress] { settable(kAudioDevicePropertyMute) + settable(kAudioDevicePropertyVolumeScalar) }

    /// The main control when there is one, otherwise the control of each channel.
    private func settable(_ selector: AudioObjectPropertySelector) -> [AudioObjectPropertyAddress] {
        func isSettable(_ address: AudioObjectPropertyAddress) -> Bool {
            var address = address
            var result = DarwinBoolean(false)
            return AudioObjectHasProperty(object, &address) && AudioObjectIsPropertySettable(object, &address, &result) == noErr && result.boolValue
        }
        func address(_ element: UInt32) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeInput, mElement: element)
        }
        let main = address(kAudioObjectPropertyElementMain)
        return isSettable(main) ? [main] : [address(1), address(2)].filter(isSettable)
    }

    private static func read<Value: BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ initial: Value) -> Value? {
        var address = address, value = initial, size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func write<Value: BitwiseCopyable>(_ value: Value, to address: AudioObjectPropertyAddress) {
        var address = address, value = value
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
    }

    private func text(_ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
