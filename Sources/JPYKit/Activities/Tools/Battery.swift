import Foundation
import IOKit.ps

@MainActor
protocol BatteryReading: AnyObject {
    /// Percent while running on battery. nil when plugged in or without a battery.
    var charge: Int? { get }
    /// False on a Mac without a battery.
    var isPluggedIn: Bool { get }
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
        guard let battery = Self.internalBattery, battery[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
              let current = battery[kIOPSCurrentCapacityKey] as? Int, let full = battery[kIOPSMaxCapacityKey] as? Int, full > 0
        else { return nil }
        return current * 100 / full
    }

    var isPluggedIn: Bool { Self.internalBattery?[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue }

    private static var internalBattery: [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        let batteries = sources.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        return batteries.first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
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
