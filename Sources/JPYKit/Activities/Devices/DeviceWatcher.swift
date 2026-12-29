import CoreAudio
import Foundation
import IOKit
import IOKit.hid

@MainActor
protocol DeviceWatching: AnyObject {
    /// Calls back when a Bluetooth device may have come or gone.
    func start(_ onChange: @escaping @MainActor () -> Void)
    func stop()
}

/// Notices headphones through the list of audio devices, and mice, keyboards and controllers through their drivers.
/// Both are public and need no permission, unlike the connect notifications of IOBluetooth.
@MainActor
final class SystemDeviceWatcher: DeviceWatching {
    private var audio: BluetoothAudioWatch?
    private var input: BluetoothInputWatch?

    nonisolated init() {}

    func start(_ onChange: @escaping @MainActor () -> Void) {
        let report: @Sendable () -> Void = { Task { @MainActor in onChange() } }
        audio = BluetoothAudioWatch(report)
        input = BluetoothInputWatch(report)
    }

    func stop() { (audio, input) = (nil, nil) }
}

private final class BluetoothAudioWatch: @unchecked Sendable {
    private let queue = DispatchQueue(label: "jpy.devices.audio", qos: .utility)
    private var block: AudioObjectPropertyListenerBlock?
    /// Used on the queue only.
    private var known: Set<AudioObjectID> = []
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    init(_ onChange: @escaping @Sendable () -> Void) {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            let now = Self.bluetoothDevices()
            guard now != known else { return }
            known = now
            onChange()
        }
        self.block = block
        queue.async { [weak self] in self?.known = Self.bluetoothDevices() }
        var address = Self.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(Self.system, &address, queue, block)
    }

    deinit {
        guard let block else { return }
        var address = Self.address(kAudioHardwarePropertyDevices)
        AudioObjectRemovePropertyListenerBlock(Self.system, &address, queue, block)
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func bluetoothDevices() -> Set<AudioObjectID> {
        var address = address(kAudioHardwarePropertyDevices), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return Set(devices.filter { device in
            var address = Self.address(kAudioDevicePropertyTransportType), transport = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr
                && [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport)
        })
    }
}

private final class BluetoothInputWatch: @unchecked Sendable {
    private let queue = DispatchQueue(label: "jpy.devices.input", qos: .utility)
    private let port = IONotificationPortCreate(kIOMainPortDefault)
    private var iterators: [io_iterator_t] = []
    private let onChange: Context

    private final class Context {
        let call: @Sendable () -> Void
        init(_ call: @escaping @Sendable () -> Void) { self.call = call }
    }

    init(_ onChange: @escaping @Sendable () -> Void) {
        self.onChange = Context(onChange)
        guard let port else { return }
        IONotificationPortSetDispatchQueue(port, queue)
        // The port is torn down on the queue before the context goes, so the callback never outlives it.
        let context = Unmanaged.passUnretained(self.onChange).toOpaque()
        for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator = io_iterator_t()
            let callback: IOServiceMatchingCallback = { context, iterator in
                guard drain(iterator), let context else { return }
                Unmanaged<Context>.fromOpaque(context).takeUnretainedValue().call()
            }
            guard IOServiceAddMatchingNotification(port, event, IOServiceMatching(kIOHIDDeviceKey), callback, context, &iterator) == KERN_SUCCESS else { continue }
            // Reading out what is there already arms the notification.
            _ = drain(iterator)
            iterators.append(iterator)
        }
    }

    deinit {
        queue.sync {
            iterators.forEach { IOObjectRelease($0) }
            if let port { IONotificationPortDestroy(port) }
        }
    }
}

/// Empties the iterator. True when a Bluetooth device was in it.
private func drain(_ iterator: io_iterator_t) -> Bool {
    var found = false
    while case let service = IOIteratorNext(iterator), service != 0 {
        defer { IOObjectRelease(service) }
        let transport = IORegistryEntryCreateCFProperty(service, kIOHIDTransportKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
        if transport?.hasPrefix("Bluetooth") == true { found = true }
    }
    return found
}
