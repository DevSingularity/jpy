import Foundation

/// Headphones and speakers that Search can connect.
@MainActor
struct QuickDevices {
    var away: () async -> [Device]
    /// nil while another one is being connected.
    var connect: (Device) async -> ConnectOutcome?

    /// What was typed after "connect". nil when it is about something else, so a device's name alone never connects it.
    nonisolated static func wanted(_ key: String) -> String? {
        let words = key.split(separator: " ").map(String.init)
        guard words.first == "connect" else { return nil }
        return words.dropFirst(words.dropFirst().first == "to" ? 2 : 1).joined(separator: " ")
    }

    /// Its name, or what it is.
    nonisolated static func score(_ device: Device, _ wanted: String) -> Double? {
        guard !wanted.isEmpty else { return 1.2 }
        return [device.name, device.kind == .speaker ? "Speaker" : "Headphones"].compactMap { SearchText($0).score(SearchText(wanted)) }.max().map { $0 + 1 }
    }

    static func text(_ device: Device, _ outcome: ConnectOutcome?) -> String {
        guard let outcome else { return "jpy is still connecting something else." }
        return outcome.advice.map { "Could not connect \(device.name). \($0)" } ?? "Connected \(device.name)"
    }
}
