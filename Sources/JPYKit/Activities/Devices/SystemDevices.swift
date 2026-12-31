import Foundation
import IOKit

protocol DeviceReading: Sendable {
    /// nil when macOS gave no usable answer.
    func read() async -> DeviceReport?
}

/// Needs no Bluetooth permission, because it asks two system tools. Only `BluetoothConnector` talks to Bluetooth itself.
struct SystemDevices: DeviceReading {
    private static let queue = DispatchQueue(label: "jpy.devices", qos: .utility)

    func read() async -> DeviceReport? {
        await withCheckedContinuation { done in
            Self.queue.async {
                let report = Self.profile().flatMap(DeviceProfile.parse)
                done.resume(returning: report.map { Self.fill($0, from: Self.registryLevels()) })
            }
        }
    }

    private static func profile() -> Data? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/sbin/system_profiler")
        // It gives up by itself after the timeout.
        process.arguments = ["-json", "-timeout", "10", "SPBluetoothDataType"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? data : nil
    }

    /// Some mice and keyboards report only through their driver.
    static func fill(_ report: DeviceReport, from levels: [String: Int]) -> DeviceReport {
        var report = report
        for index in report.devices.indices where report.devices[index].isConnected && report.devices[index].battery.lowest == nil {
            report.devices[index].battery.main = levels[report.devices[index].id]
        }
        return report
    }

    static func registryLevels() -> [String: Int] {
        var iterator = io_iterator_t()
        let matching = ["IOPropertyExistsMatch": "BatteryPercent"] as CFDictionary
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var levels: [String: Int] = [:]
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            let address = ["DeviceAddress", "SerialNumber"].lazy.compactMap { value($0) as? String }.compactMap(Device.id(fromAddress:)).first
            if let address, let level = DeviceProfile.percent(value("BatteryPercent")) { levels[address] = level }
        }
        return levels
    }
}
