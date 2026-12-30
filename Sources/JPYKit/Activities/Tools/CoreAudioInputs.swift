import CoreAudio
import Foundation

@MainActor
final class CoreAudioInputs: AudioInputs {
    private var system: [AudioListener] = []
    private var device: [AudioListener] = []
    private var onChange: (@MainActor () -> Void)?

    nonisolated init() {}

    var current: (any InputDevice)? { CoreAudioInput.current }

    var all: [any InputDevice] {
        AudioObject.choosable(kAudioObjectPropertyScopeInput).map(CoreAudioInput.init).map { (input: $0, name: $0.name) }.sorted { ($0.name, $0.input.object) < ($1.name, $1.input.object) }.map(\.input)
    }

    func select(_ id: String) -> Bool {
        guard let input = AudioObject.choosable(kAudioObjectPropertyScopeInput).map(CoreAudioInput.init).first(where: { $0.id == id }) else { return false }
        return AudioObject.setDefault(kAudioHardwarePropertyDefaultInputDevice, to: input.object)
    }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        system = [CoreAudioInput.defaultInput, AudioObject.address(kAudioHardwarePropertyDevices)].compactMap { address in
            AudioListener(object: AudioObject.system, address: address) { [weak self] in
                self?.followDevice()
                self?.onChange?()
            }
        }
        followDevice()
    }

    func stopListening() { (system, device, onChange) = ([], [], nil) }

    private func followDevice() {
        guard let input = CoreAudioInput.current else { return device = [] }
        device = input.controls.compactMap { address in
            AudioListener(object: input.object, address: address) { [weak self] in self?.onChange?() }
        }
    }
}

struct CoreAudioInput: InputDevice {
    let object: AudioObjectID

    static let defaultInput = AudioObject.address(kAudioHardwarePropertyDefaultInputDevice)

    static var current: CoreAudioInput? {
        AudioObject.read(AudioObject.system, defaultInput, AudioObjectID(kAudioObjectUnknown)).flatMap { $0 == kAudioObjectUnknown ? nil : CoreAudioInput(object: $0) }
    }

    var id: String { AudioObject.text(object, kAudioDevicePropertyDeviceUID) ?? "\(object)" }
    var name: String { AudioObject.text(object, kAudioObjectPropertyName) ?? "Microphone" }

    var mute: Bool? {
        let values = settable(kAudioDevicePropertyMute).compactMap { AudioObject.read(object, $0, UInt32(0)) }
        return values.isEmpty ? nil : values.allSatisfy { $0 != 0 }
    }

    var volume: Float? { settable(kAudioDevicePropertyVolumeScalar).compactMap { AudioObject.read(object, $0, Float32(0)) }.max() }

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
        let main = AudioObject.address(selector, scope: kAudioObjectPropertyScopeInput)
        return isSettable(main) ? [main] : [1, 2].map { AudioObject.address(selector, scope: kAudioObjectPropertyScopeInput, element: $0) }.filter(isSettable)
    }

    private func write<Value: BitwiseCopyable>(_ value: Value, to address: AudioObjectPropertyAddress) {
        var address = address, value = value
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
    }
}
