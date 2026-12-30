import CoreAudio
import Foundation

@MainActor
final class CoreAudioOutputs: AudioOutputs {
    private var listeners: [AudioListener] = []

    nonisolated init() {}

    var current: UInt32? { AudioOutput.defaultDevice }

    var all: [OutputDevice] { Self.list() }

    nonisolated static func list() -> [OutputDevice] {
        AudioObject.devices()
            .filter { AudioObject.read($0, AudioObject.address(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioObjectPropertyScopeOutput), UInt32(0)) == 1
                && AudioObject.read($0, AudioObject.address(kAudioDevicePropertyIsHidden), UInt32(0)) != 1 }
            .map { OutputDevice(id: $0, name: AudioObject.text($0, kAudioObjectPropertyName) ?? "Speakers") }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    func select(_ id: UInt32) -> Bool {
        var address = AudioObject.address(kAudioHardwarePropertyDefaultOutputDevice), device = id
        return AudioObjectSetPropertyData(AudioObject.system, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &device) == noErr
    }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        listeners = [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices].compactMap {
            AudioListener(object: AudioObject.system, address: AudioObject.address($0), change: onChange)
        }
    }

    func stopListening() { listeners = [] }
}
