import SwiftUI

/// Something to say about a device for a few seconds.
struct DeviceAlert: Equatable {
    enum Reason { case connected, low }

    var reason: Reason
    var name: String
    var symbol: String
    /// nil when the device reports none.
    var battery: Int?
    /// "About 5h left", once that is known.
    var timeLeft: String?

    var event: HUDEvent {
        let words = [NextEvent.short(name, limit: 16), battery.map { "\($0)%" }].compactMap { $0 }.joined(separator: " ")
        if reason == .low, let timeLeft { return HUDEvent(kind: .limit, symbol: symbol, tint: Theme.red, level: nil, text: timeLeft, leading: words) }
        return HUDEvent(kind: .limit, symbol: symbol, tint: reason == .low ? Theme.red : battery.map { BatteryTint.color($0) } ?? Theme.primary,
                        level: nil, text: words)
    }
}

/// Decides what is news. The first look only learns what is already there.
struct DeviceAlerts {
    private var connected: Set<String>?
    /// Headphones that arrived without telling their battery yet.
    private var waiting: Set<String> = []
    /// The level below which each one warned last.
    private var warned: [String: Int] = [:]

    /// A device has to recover this far before it can warn again.
    private static let recovery = 5

    var isWaiting: Bool { !waiting.isEmpty }

    /// One at a time, so two alerts never replace each other. `isPatient` holds an arrival back until its battery is known.
    /// While nobody can see it, a low battery waits and an arrival is no longer news.
    mutating func next(_ devices: [Device], options: DevicesOptions, isPatient: Bool = false, isSeen: Bool = true,
                       timeLeft: (Device) -> String? = { _ in nil }) -> DeviceAlert? {
        let present = options.shown(devices)
        let ids = Set(devices.filter(\.isConnected).map(\.id))
        let arrived = connected.map { ids.subtracting($0) } ?? []
        connected = ids
        waiting = options.announcesHeadphones ? waiting.union(present.filter { $0.kind == .headphones && arrived.contains($0.id) }.map(\.id)).intersection(ids) : []
        for device in devices where (device.battery.lowest ?? 0) >= options.warnBelow + Self.recovery { warned[device.id] = nil }

        guard isSeen else {
            waiting = []
            return nil
        }
        /// Once when it runs low, and a last time at half of that.
        func level(_ device: Device) -> Int? {
            guard let battery = device.battery.lowest else { return nil }
            return [options.warnBelow / 2, options.warnBelow].first { battery < $0 }
        }
        func alert(_ reason: DeviceAlert.Reason, _ device: Device) -> DeviceAlert {
            // The battery is in this alert already.
            if let level = level(device) { warned[device.id] = level }
            return DeviceAlert(reason: reason, name: options.name(of: device), symbol: device.symbol, battery: device.battery.lowest, timeLeft: timeLeft(device))
        }
        if let device = present.first(where: { waiting.contains($0.id) && (!isPatient || $0.battery.lowest != nil) }) {
            waiting.remove(device.id)
            return alert(.connected, device)
        }
        return present.first { device in level(device).map { $0 < warned[device.id] ?? .max } ?? false }.map { alert(.low, $0) }
    }
}
