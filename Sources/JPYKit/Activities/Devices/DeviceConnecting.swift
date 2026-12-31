import CoreBluetooth
import IOBluetooth

enum ConnectOutcome: Sendable {
    case connected, notAllowed, notReached

    /// What to do about it. nil when it worked.
    var advice: String? {
        switch self {
        case .connected: nil
        case .notAllowed: "Allow jpy under Bluetooth in System Settings."
        case .notReached: "Check that it is on and near this Mac."
        }
    }
}

protocol DeviceConnecting: Sendable {
    /// macOS asks for Bluetooth the first time, so call it only when somebody pressed Connect.
    func connect(_ id: String) async -> ConnectOutcome
}

/// The only part of jpy that talks to Bluetooth itself. There is no way back, because macOS connects headphones again on its own.
struct BluetoothConnector: DeviceConnecting {
    /// The calls block, and nothing promises that two of them get along.
    private static let queue = DispatchQueue(label: "jpy.devices.connect", qos: .userInitiated)
    /// In steps of 0.625 ms, so 10 seconds.
    private static let pageTimeout: BluetoothHCIPageTimeout = 16_000
    /// For a call that does not keep to that.
    private static let limit = DispatchTimeInterval.seconds(15)

    func connect(_ id: String) async -> ConnectOutcome {
        // macOS ends an app that asks without a reason in its Info.plist.
        guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") is String, await BluetoothAccess.isAllowed() else { return .notAllowed }
        return await withCheckedContinuation { done in
            let answer = FirstAnswer(done)
            Self.queue.async { answer.give(Self.open(id)) }
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.limit) { answer.give(.notReached) }
        }
    }

    private static func open(_ id: String) -> ConnectOutcome {
        guard let device = IOBluetoothDevice(addressString: address(id)) else { return .notReached }
        if device.isConnected() { return .connected }
        let result = device.openConnection(nil, withPageTimeout: pageTimeout, authenticationRequired: false)
        return result == kIOReturnSuccess || device.isConnected() ? .connected : .notReached
    }

    /// "a0-00-00-00-00-01", as IOBluetooth writes it.
    static func address(_ id: String) -> String {
        stride(from: 0, to: id.count, by: 2).map { String(id.dropFirst($0).prefix(2)) }.joined(separator: "-")
    }
}

private final class FirstAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<ConnectOutcome, Never>?

    init(_ done: CheckedContinuation<ConnectOutcome, Never>) { self.done = done }

    func give(_ outcome: ConnectOutcome) {
        lock.lock()
        let done = done
        self.done = nil
        lock.unlock()
        done?.resume(returning: outcome)
    }
}

/// Brings up the question of macOS the first time, and waits for the answer.
@MainActor
private final class BluetoothAccess: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager?
    private var answer: CheckedContinuation<Void, Never>?

    static func isAllowed() async -> Bool {
        if CBManager.authorization == .notDetermined { await BluetoothAccess().ask() }
        return CBManager.authorization == .allowedAlways
    }

    private func ask() async {
        await withCheckedContinuation { done in
            answer = done
            manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            // Somebody who leaves the question open can press Connect again after answering it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { self.finish() }
        }
        manager = nil
    }

    private func finish() {
        answer?.resume()
        answer = nil
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { if CBManager.authorization != .notDetermined { finish() } }
    }
}
