import Foundation
import IOKit.ps

struct BatteryStatus: Equatable, Sendable {
    var level: Double
    var isCharging: Bool
}

/// What macOS knows about the charger and how long it still takes. Each part can be missing.
struct ChargerDetails: Equatable, Sendable {
    var watts: Int?
    /// macOS needs a minute or more after plugging in to work this out.
    var fullAt: Date?

    /// "68 W, full around 14:20". nil when nothing is known.
    func text(isShort: Bool = false, locale: Locale = .current, zone: TimeZone = .current) -> String? {
        let full = fullText(isShort: isShort, locale: locale, zone: zone)
        if let watts { return ["\(watts) W", full].compactMap { $0 }.joined(separator: ", ") }
        return full.map { $0.prefix(1).uppercased() + $0.dropFirst() }
    }

    func fullText(isShort: Bool = false, locale: Locale = .current, zone: TimeZone = .current) -> String? {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = zone
        return fullAt.map { "full \(isShort ? "" : "around ")\($0.formatted(style))" }
    }
}

struct PowerReading: Sendable {
    var battery: BatteryStatus
    var isPluggedIn: Bool
    var charger = ChargerDetails()

    func justReachedLowBattery(from previous: PowerReading, threshold: Double) -> Bool {
        !isPluggedIn && battery.level <= threshold && (previous.isPluggedIn || previous.battery.level > threshold)
    }

    static func read() -> Self? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else { return nil }

        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  var reading = PowerReading(details, at: Date()) else { continue }
            if reading.isPluggedIn, let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] {
                reading.charger.watts = Self.watts(adapter)
            }
            return reading
        }
        return nil
    }

    /// nil for anything but the battery inside this Mac.
    init?(_ details: [String: Any], at now: Date) {
        guard details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let current = details[kIOPSCurrentCapacityKey] as? Int,
              let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0,
              let state = details[kIOPSPowerSourceStateKey] as? String else { return nil }
        battery = BatteryStatus(level: min(max(Double(current) / Double(maximum), 0), 1), isCharging: details[kIOPSIsChargingKey] as? Bool == true)
        isPluggedIn = state == kIOPSACPowerValue
        // -1 while macOS is still working it out.
        if isPluggedIn, battery.isCharging, let minutes = details[kIOPSTimeToFullChargeKey] as? Int, (1...24 * 60).contains(minutes) {
            charger.fullAt = Self.roundedUp(now + Double(minutes) * 60)
        }
    }

    init(battery: BatteryStatus, isPluggedIn: Bool, charger: ChargerDetails = ChargerDetails()) {
        (self.battery, self.isPluggedIn, self.charger) = (battery, isPluggedIn, charger)
    }

    /// Zero while the charger has not told yet.
    static func watts(_ adapter: [String: Any]) -> Int? {
        (adapter[kIOPSPowerAdapterWattsKey] as? Int).flatMap { (1...1000).contains($0) ? $0 : nil }
    }

    /// The estimate changes by a few minutes all the time, so closer than five is not true.
    private static func roundedUp(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 300).rounded(.up) * 300)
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
