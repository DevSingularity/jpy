import Foundation
import IOKit.ps

struct BatteryStatus: Equatable, Sendable {
    var level: Double
    var isCharging: Bool
}

struct PowerReading: Sendable {
    var battery: BatteryStatus
    var isPluggedIn: Bool

    func justReachedLowBattery(from previous: PowerReading, threshold: Double) -> Bool {
        !isPluggedIn && battery.level <= threshold && (previous.isPluggedIn || previous.battery.level > threshold)
    }

    static func read() -> Self? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else { return nil }

        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = details[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0,
                  let state = details[kIOPSPowerSourceStateKey] as? String else { continue }

            return PowerReading(battery: BatteryStatus(level: min(max(Double(current) / Double(maximum), 0), 1),
                                                       isCharging: details[kIOPSIsChargingKey] as? Bool == true),
                                isPluggedIn: state == kIOPSACPowerValue)
        }
        return nil
    }
}

final class PowerSourceWatch: @unchecked Sendable {
    private var source: CFRunLoopSource?
    private let changed: @MainActor () -> Void

    init?(changed: @escaping @MainActor () -> Void) {
        self.changed = changed
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<PowerSourceWatch>.fromOpaque(context).takeUnretainedValue().changed()
            }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() else { return nil }
        self.source = source
    }

    @MainActor func start() {
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    deinit {
        if let source { CFRunLoopSourceInvalidate(source) }
    }
}
