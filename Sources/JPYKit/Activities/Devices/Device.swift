import Foundation

/// A paired Bluetooth device as macOS describes it.
struct Device: Identifiable, Hashable, Sendable {
    enum Kind: Sendable {
        case headphones, speaker, mouse, trackpad, keyboard, controller, phone, tablet, watch, other

        var symbol: String {
            switch self {
            case .headphones: "headphones"
            case .speaker: "hifispeaker.fill"
            case .mouse: "computermouse.fill"
            case .trackpad: "rectangle.and.hand.point.up.left.fill"
            case .keyboard: "keyboard.fill"
            case .controller: "gamecontroller.fill"
            case .phone: "iphone"
            case .tablet: "ipad"
            case .watch: "applewatch"
            case .other: "dot.radiowaves.left.and.right"
            }
        }
    }

    /// The Bluetooth address, twelve lowercase hex digits.
    var id: String
    var name: String
    var kind: Kind
    var isConnected = true
    var battery = BatteryLevels()

    /// Two separate levels mean two separate buds.
    var symbol: String { kind == .headphones && battery.isSplit ? "earbuds" : kind.symbol }

    /// What jpy can bring back. The rest connect by themselves when they are used.
    var canConnect: Bool { !isConnected && (kind == .headphones || kind == .speaker) }

    static func id(fromAddress address: String) -> String? {
        let digits = address.lowercased().filter(\.isHexDigit)
        return digits.count == 12 ? digits : nil
    }
}

/// Percent for each part that reported one. A part that did not stays nil.
struct BatteryLevels: Hashable, Sendable {
    var main: Int?
    var left: Int?
    var right: Int?
    var chargingCase: Int?

    struct Part: Identifiable, Equatable {
        var title: String
        var short: String
        var level: Int
        var id: String { title }
    }

    var isSplit: Bool { left != nil || right != nil }

    /// What runs out first. An empty case does not silence the buds, so it counts only on its own.
    var lowest: Int? { [main, left, right].compactMap { $0 }.min() ?? chargingCase }

    /// Empty when a single number says it all.
    var parts: [Part] {
        guard isSplit || (main != nil && chargingCase != nil) else { return [] }
        return [("Left", "L", left), ("Right", "R", right), ("Battery", "", isSplit ? nil : main), ("Case", "Case", chargingCase)]
            .compactMap { title, short, level in level.map { Part(title: title, short: short, level: $0) } }
    }
}

/// One look at Bluetooth.
struct DeviceReport: Equatable, Sendable {
    enum State: Sendable { case on, off, unauthorized }

    var state = State.on
    /// Connected and merely paired ones.
    var devices: [Device] = []
}
