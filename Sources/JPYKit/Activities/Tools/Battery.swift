import Foundation
import IOKit.ps

@MainActor
protocol BatteryReading: AnyObject {
    /// Percent while running on battery. nil when plugged in or without a battery.
    var charge: Int? { get }
    /// Calls back when the charge or the power source changes.
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stopListening()
}

@MainActor
final class Battery: BatteryReading {
    private var source: CFRunLoopSource?
    private var onChange: (@MainActor () -> Void)?

    nonisolated init() {}

    var charge: Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        let batteries = sources.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        guard let battery = batteries.first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }),
              battery[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
              let current = battery[kIOPSCurrentCapacityKey] as? Int, let full = battery[kIOPSMaxCapacityKey] as? Int, full > 0
        else { return nil }
        return current * 100 / full
    }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated { Unmanaged<Battery>.fromOpaque(context).takeUnretainedValue().onChange?() }
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
    }

    func stopListening() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
        onChange = nil
    }
}
