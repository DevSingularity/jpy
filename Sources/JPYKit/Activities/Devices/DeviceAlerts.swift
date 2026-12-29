import SwiftUI

/// Something to say about a device for a few seconds.
struct DeviceAlert: Equatable {
    enum Reason { case connected, low }

    var reason: Reason
    var name: String
    var symbol: String
    /// nil when the device reports none.
    var battery: Int?

    var event: HUDEvent {
        let words = [NextEvent.short(name, limit: 16), battery.map { "\($0)%" }].compactMap { $0 }.joined(separator: " ")
        return HUDEvent(kind: .limit, symbol: symbol, tint: reason == .low ? Theme.red : battery.map { BatteryTint.color($0) } ?? Theme.primary,
                        level: nil, text: words)
    }
}

/// Decides what is news. The first look only learns what is already there.
struct DeviceAlerts {
    private var connected: Set<String>?
    /// Headphones that arrived without telling their battery yet.
    private var waiting: Set<String> = []
    private var warned: Set<String> = []

    /// A device has to recover this far before it can warn again.
    private static let recovery = 5

    var isWaiting: Bool { !waiting.isEmpty }

    /// One at a time, so two alerts never replace each other. `isPatient` holds an arrival back until its battery is known.
    mutating func next(_ devices: [Device], options: DevicesOptions, isPatient: Bool = false) -> DeviceAlert? {
        let present = options.shown(devices)
        let ids = Set(devices.filter(\.isConnected).map(\.id))
        let arrived = connected.map { ids.subtracting($0) } ?? []
        connected = ids
        waiting = options.announcesHeadphones ? waiting.union(present.filter { $0.kind == .headphones && arrived.contains($0.id) }.map(\.id)).intersection(ids) : []
        for device in devices where (device.battery.lowest ?? 0) >= options.warnBelow + Self.recovery { warned.remove(device.id) }

        func isLow(_ device: Device) -> Bool { device.battery.lowest.map { $0 < options.warnBelow } ?? false }
        func alert(_ reason: DeviceAlert.Reason, _ device: Device) -> DeviceAlert {
            // The battery is in this alert already.
            if isLow(device) { warned.insert(device.id) }
            return DeviceAlert(reason: reason, name: options.name(of: device), symbol: device.symbol, battery: device.battery.lowest)
        }
        if let device = present.first(where: { waiting.contains($0.id) && (!isPatient || $0.battery.lowest != nil) }) {
            waiting.remove(device.id)
            return alert(.connected, device)
        }
        return present.first { isLow($0) && !warned.contains($0.id) }.map { alert(.low, $0) }
    }
}
