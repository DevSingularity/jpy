import CoreAudio
import Foundation

@MainActor
final class CoreAudioOutputs: AudioOutputs {
    private var listeners: [AudioListener] = []
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    nonisolated init() {}

    var current: UInt32? { AudioOutput.defaultDevice }

    var all: [OutputDevice] {
        Self.devices()
            .filter { Self.number($0, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioObjectPropertyScopeOutput) == 1
                && Self.number($0, kAudioDevicePropertyIsHidden) != 1 }
            .map { OutputDevice(id: $0, name: Self.name(of: $0) ?? "Speakers") }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    func select(_ id: UInt32) -> Bool {
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice), device = id
        return AudioObjectSetPropertyData(Self.system, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &device) == noErr
    }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        listeners = [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices].compactMap {
            AudioListener(object: Self.system, address: Self.address($0), change: onChange)
        }
    }

    func stopListening() { listeners = [] }

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func devices() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyDevices), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return Array(devices.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func number(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(selector, scope: scope), value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func name(of device: AudioObjectID) -> String? {
        var address = address(kAudioObjectPropertyName), value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
