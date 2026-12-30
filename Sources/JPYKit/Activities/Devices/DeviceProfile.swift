import Foundation

/// Reads the JSON of `system_profiler SPBluetoothDataType`.
enum DeviceProfile {
    static func parse(_ data: Data) -> DeviceReport? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        // No Bluetooth hardware leaves the list empty.
        guard let section = sections.first else { return DeviceReport(state: .off) }
        switch (section["controller_properties"] as? [String: Any])?["controller_state"] as? String {
        case "attrib_off": return DeviceReport(state: .off)
        case "attrib_unauthorized": return DeviceReport(state: .unauthorized)
        default: break
        }
        let devices = devices(in: section["device_connected"], isConnected: true) + devices(in: section["device_not_connected"], isConnected: false)
        var seen: Set<String> = []
        return DeviceReport(devices: devices.filter { seen.insert($0.id).inserted })
    }

    /// Every entry is a dictionary with the device's name as its only key.
    private static func devices(in list: Any?, isConnected: Bool) -> [Device] {
        (list as? [[String: Any]] ?? []).flatMap { $0 }.compactMap { name, value in
            guard let fields = value as? [String: Any], let id = (fields["device_address"] as? String).flatMap(Device.id(fromAddress:)),
                  let name = UntrustedText.line(name, limit: 80) else { return nil }
            func level(_ part: String) -> Int? { percent(fields["device_batteryLevel\(part)"]) }
            // A device that left has no current level, whatever is still on record.
            let battery = isConnected ? BatteryLevels(main: level("Main"), left: level("Left"), right: level("Right"), chargingCase: level("Case")) : .init()
            return Device(id: id, name: name,
                          kind: kind(minorType: fields["device_minorType"] as? String, services: fields["device_services"] as? String ?? ""),
                          isConnected: isConnected, battery: battery)
        }
    }

    /// "87%". A connected part cannot be at zero, so zero means it did not answer.
    static func percent(_ value: Any?) -> Int? {
        let number = (value as? Int) ?? (value as? String).flatMap { Int($0.prefix { $0.isNumber }) }
        return number.flatMap { (1...100).contains($0) ? $0 : nil }
    }

    static func kind(minorType: String?, services: String) -> Device.Kind {
        let words: [(String, Device.Kind)] = [
            ("headphone", .headphones), ("headset", .headphones), ("hands", .headphones), ("speaker", .speaker), ("audio", .speaker),
            ("mouse", .mouse), ("trackpad", .trackpad), ("keyboard", .keyboard), ("combo", .keyboard), ("gamepad", .controller), ("joystick", .controller),
            ("microphone", .other), ("phone", .phone), ("tablet", .tablet), ("watch", .watch),
        ]
        let type = (minorType ?? "").lowercased()
        if let match = words.first(where: { type.contains($0.0) }) { return match.1 }
        return services.contains("A2DP") ? .headphones : .other
    }
}
