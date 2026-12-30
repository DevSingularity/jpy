import CoreAudio
import Foundation

@MainActor
final class CoreAudioOutputs: AudioOutputs {
    private var listeners: [AudioListener] = []

    nonisolated init() {}

    var current: UInt32? { AudioOutput.defaultDevice }

    var all: [OutputDevice] { Self.list() }

    nonisolated static func list() -> [OutputDevice] {
        AudioObject.choosable(kAudioObjectPropertyScopeOutput)
            .map { OutputDevice(id: $0, name: AudioObject.text($0, kAudioObjectPropertyName) ?? "Speakers") }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    func select(_ id: UInt32) -> Bool { AudioObject.setDefault(kAudioHardwarePropertyDefaultOutputDevice, to: id) }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        listeners = [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices].compactMap {
            AudioListener(object: AudioObject.system, address: AudioObject.address($0), change: onChange)
        }
    }

    func stopListening() { listeners = [] }
}

extension AudioObject {
    /// What macOS itself offers as input or output.
    static func choosable(_ scope: AudioObjectPropertyScope) -> [AudioObjectID] {
        devices().filter { read($0, address(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: scope), UInt32(0)) == 1 && read($0, address(kAudioDevicePropertyIsHidden), UInt32(0)) != 1 }
    }

    /// False when macOS refuses.
    static func setDefault(_ selector: AudioObjectPropertySelector, to device: AudioObjectID) -> Bool {
        var address = address(selector), device = device
        return AudioObjectSetPropertyData(system, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &device) == noErr
    }
}
