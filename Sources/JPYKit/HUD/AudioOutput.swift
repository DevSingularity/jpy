import CoreAudio
import Foundation

struct AudioState: Equatable {
    var level: Double
    var isMuted: Bool

    var symbol: String {
        if isMuted { return "speaker.slash.fill" }
        switch level {
        case ...0: return "speaker.fill"
        case ...0.33: return "speaker.wave.1.fill"
        case ...0.66: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}

final class AudioListener {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock

    init?(object: AudioObjectID, address: AudioObjectPropertyAddress, change: @escaping @MainActor () -> Void) {
        self.object = object
        self.address = address
        block = { _, _ in MainActor.assumeIsolated { change() } }
        guard AudioObjectAddPropertyListenerBlock(object, &self.address, .main, block) == noErr else { return nil }
    }

    deinit { AudioObjectRemovePropertyListenerBlock(object, &address, .main, block) }
}

struct AudioOutput {
    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let defaultAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private static let dataSourceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyDataSource, mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    private static let modelAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyModelUID, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    static var defaultDevice: AudioDeviceID? {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var address = defaultAddress
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        return device
    }

    static func observeDefault(change: @escaping @MainActor () -> Void) -> AudioListener? {
        AudioListener(object: system, address: defaultAddress, change: change)
    }

    let device: AudioDeviceID
    private let volumes: [AudioObjectPropertyAddress]
    private let mutes: [AudioObjectPropertyAddress]

    init(device: AudioDeviceID) {
        self.device = device
        let channels = Self.outputChannels(of: device)
        volumes = Self.controls(kAudioDevicePropertyVolumeScalar, device: device, channels: channels)
        mutes = Self.controls(kAudioDevicePropertyMute, device: device, channels: channels)
    }

    var state: AudioState? {
        let values = volumes.compactMap { read($0, defaultValue: Float32.zero) }
        guard let level = values.max(), level.isFinite else { return nil }
        let muteValues = mutes.compactMap { read($0, defaultValue: UInt32.zero) }
        return AudioState(level: min(max(Double(level), 0), 1),
                          isMuted: !muteValues.isEmpty && muteValues.allSatisfy { $0 != 0 })
    }

    func observe(change: @escaping @MainActor () -> Void) -> [AudioListener] {
        (volumes + mutes).compactMap { AudioListener(object: device, address: $0, change: change) }
    }

    var usesHeadphones: Bool {
        let source = read(Self.dataSourceAddress, defaultValue: UInt32.zero)
        if source == 0x6864_706e { return true }
        if source == 0x6973_706b { return false }
        if streamHasHeadphones { return true }
        let model = read(Self.modelAddress, defaultValue: nil as Unmanaged<CFString>?) ?? nil
        return Self.isHeadphoneOutput(source: source, model: model.map { $0.takeRetainedValue() as String })
    }

    static func isHeadphoneOutput(source: UInt32?, model: String?) -> Bool {
        // The HAL uses 'hdpn' for an analog headphone port.
        if source == 0x6864_706e { return true }
        if source == 0x6973_706b { return false }
        guard let model else { return false }
        return ["airpods", "headphone", "headset", "earbud"].contains { model.localizedCaseInsensitiveContains($0) }
    }

    private var streamHasHeadphones: Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                  mScope: kAudioDevicePropertyScopeOutput,
                                                  mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioStreamID>.stride else { return false }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.stride)
        guard streams.withUnsafeMutableBytes({
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0.baseAddress!)
        }) == noErr else { return false }

        let terminal = AudioObjectPropertyAddress(mSelector: kAudioStreamPropertyTerminalType,
                                                   mScope: kAudioObjectPropertyScopeGlobal,
                                                   mElement: kAudioObjectPropertyElementMain)
        return streams.contains { stream in
            read(terminal, defaultValue: UInt32.zero, object: stream) == kAudioStreamTerminalTypeHeadphones
        }
    }

    func observeHeadphoneSource(change: @escaping @MainActor () -> Void) -> AudioListener? {
        AudioListener(object: device, address: Self.dataSourceAddress, change: change)
    }

    func apply(_ key: MediaKey.Key, fine: Bool) -> Bool {
        guard !volumes.isEmpty, volumes.allSatisfy(isSettable), let state else { return false }
        if key == .mute { return setMute(!state.isMuted) }
        let up = key == .volumeUp
        return move(from: state, to: MediaKey.steppedLevel(state.level, up: up, fine: fine), unmutes: up)
    }

    func set(_ level: Double) -> Bool {
        guard !volumes.isEmpty, volumes.allSatisfy(isSettable), let state else { return false }
        return move(from: state, to: level, unmutes: level > 0)
    }

    private func move(from state: AudioState, to target: Double, unmutes: Bool) -> Bool {
        let old = volumes.compactMap { read($0, defaultValue: Float32.zero) }
        guard old.count == volumes.count else { return false }
        let delta = Float32(target - state.level)
        let next = old.map { min(max($0 + delta, 0), 1) }
        guard writeAll(volumes, from: old, to: next) else { return false }
        if unmutes, state.isMuted, !setMute(false) {
            _ = writeAll(volumes, from: next, to: old)
            return false
        }
        return true
    }

    private func setMute(_ muted: Bool) -> Bool {
        guard !mutes.isEmpty, mutes.allSatisfy(isSettable) else { return false }
        let old = mutes.compactMap { read($0, defaultValue: UInt32.zero) }
        let next = Array(repeating: UInt32(muted ? 1 : 0), count: mutes.count)
        return old.count == mutes.count && writeAll(mutes, from: old, to: next)
    }

    private func isSettable(_ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    private func read<Value>(_ address: AudioObjectPropertyAddress, defaultValue: Value, object: AudioObjectID? = nil) -> Value? {
        var address = address
        var size = UInt32(MemoryLayout<Value>.size)
        var value = defaultValue
        let result = withUnsafeMutableBytes(of: &value) {
            AudioObjectGetPropertyData(object ?? device, &address, 0, nil, &size, $0.baseAddress!)
        }
        return result == noErr && size == MemoryLayout<Value>.size ? value : nil
    }

    private func writeAll<Value: Equatable>(_ addresses: [AudioObjectPropertyAddress], from old: [Value], to next: [Value]) -> Bool {
        for index in addresses.indices where old[index] != next[index] {
            guard write(addresses[index], value: next[index]) else {
                for written in 0..<index where old[written] != next[written] {
                    _ = write(addresses[written], value: old[written])
                }
                return false
            }
        }
        return true
    }

    private func write<Value>(_ address: AudioObjectPropertyAddress, value: Value) -> Bool {
        var address = address
        return withUnsafeBytes(of: value) {
            AudioObjectSetPropertyData(device, &address, 0, nil, UInt32($0.count), $0.baseAddress!) == noErr
        }
    }

    private static func controls(_ selector: AudioObjectPropertySelector, device: AudioDeviceID,
                                 channels: [AudioObjectPropertyElement]) -> [AudioObjectPropertyAddress] {
        func address(_ element: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
        }

        var main = address(kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(device, &main) { return [main] }
        return channels.map(address).filter { address in
            var property = address
            return AudioObjectHasProperty(device, &property)
        }
    }

    private static func outputChannels(of device: AudioDeviceID) -> [AudioObjectPropertyElement] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                 mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioBufferList>.size else { return [] }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, buffer) == noErr else { return [] }
        let list = UnsafeMutableAudioBufferListPointer(buffer.assumingMemoryBound(to: AudioBufferList.self))
        let count = list.reduce(UInt32.zero) { $0 + $1.mNumberChannels }
        return count == 0 ? [] : Array(1...count)
    }
}
