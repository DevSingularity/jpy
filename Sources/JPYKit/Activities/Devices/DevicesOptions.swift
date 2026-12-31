/// What people can change about Devices. Every value needs a default.
struct DevicesOptions: Codable, Equatable {
    static let warnings = [0, 10, 20, 30]

    /// Addresses in the order you put them. The rest follow, lowest battery first.
    var order: [String] = []
    var hidden: Set<String> = []
    /// Your own names by address.
    var names: [String: String] = [:]
    /// Percent. Zero means never.
    var warnBelow = 20
    var announcesHeadphones = true
    /// The device shown while closed. nil shows whichever has the least battery.
    var closedDevice: String?
    /// Nothing shows while closed until that device runs low.
    var closedOnlyWhenLow = false
    /// A row for this Mac while its battery charges.
    var showsCharging = true
}

extension DevicesOptions {
    func name(of device: Device) -> String {
        let own = names[device.id]?.trimmingCharacters(in: .whitespaces) ?? ""
        return own.isEmpty ? device.name : own
    }

    mutating func rename(_ device: Device, to name: String) {
        names[device.id] = name.isEmpty || name == device.name ? nil : name
    }

    /// Yours first, then connected ones, then by battery. Without a reading comes last.
    func sorted(_ devices: [Device]) -> [Device] {
        func rank(_ device: Device) -> (Int, Int, Int, String, String) {
            (order.firstIndex(of: device.id) ?? order.count, device.isConnected ? 0 : 1, device.battery.lowest ?? 101, device.name, device.id)
        }
        return devices.sorted { rank($0) < rank($1) }
    }

    /// What the tile shows.
    func shown(_ devices: [Device]) -> [Device] {
        sorted(devices.filter { $0.isConnected && !hidden.contains($0.id) })
    }

    /// Headphones and speakers that can be connected.
    func away(_ devices: [Device]) -> [Device] {
        sorted(devices.filter { $0.canConnect && !hidden.contains($0.id) })
    }

    /// Fixes the order as seen, then moves one device within it.
    mutating func move(_ id: String, by offset: Int, in devices: [Device]) {
        var ids = sorted(devices).map(\.id)
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        order = ids
    }

    /// Without a warning there is still a level at which a battery counts as low.
    var lowBelow: Int { warnBelow > 0 ? warnBelow : 10 }

    /// nil when the device to show is away, reports nothing, or is fine and only a low one should show.
    func closed(_ devices: [Device]) -> Device? {
        let candidates = shown(devices).filter { device in device.battery.lowest.map { !closedOnlyWhenLow || $0 < lowBelow } ?? false }
        guard let closedDevice else { return Self.lowest(candidates) }
        return candidates.first { $0.id == closedDevice }
    }

    static func lowest(_ devices: [Device]) -> Device? {
        devices.filter { $0.battery.lowest != nil }.min { ($0.battery.lowest ?? 0) < ($1.battery.lowest ?? 0) }
    }
}
