import Foundation
import IOKit.ps

struct BatteryStatus: Equatable {
    var level: Double
    var isCharging: Bool
}

struct PowerReading {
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
