import SwiftUI

/// A colour written as text, such as #FF6B2C, rgb(255, 107, 44) or hsl(18, 100%, 59%).
struct ClipboardColor: Equatable {
    var red: Double, green: Double, blue: Double
    var alpha = 1.0

    init?(_ string: String) {
        let text = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.count <= 40 else { return nil }
        if let match = text.wholeMatch(of: #/(?:\#|0x)([0-9a-f]+)/#) {
            self.init(hex: String(match.1), allowsShort: text.hasPrefix("#"))
        } else if let match = text.wholeMatch(of: #/(rgb|hsl)a?\(([^)]*)\)/#) {
            let parts = match.2.split { ", /".contains($0) }
            let numbers = parts.compactMap { Double($0.replacing("%", with: "").replacing("deg", with: "")) }
            guard numbers.count == parts.count, (3...4).contains(numbers.count) else { return nil }
            let alpha = numbers.count == 4 ? (parts[3].hasSuffix("%") ? numbers[3] / 100 : numbers[3]) : 1
            if match.1 == "rgb" {
                self.init(red: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255, alpha: alpha)
            } else {
                self.init(hue: numbers[0], saturation: numbers[1] / 100, lightness: numbers[2] / 100, alpha: alpha)
            }
            guard [red, green, blue, alpha].allSatisfy({ (0...1).contains($0) }) else { return nil }
        } else {
            return nil
        }
    }

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }

    private init?(hex: String, allowsShort: Bool) {
        let isShort = hex.count == 3 || hex.count == 4
        guard hex.count == 6 || hex.count == 8 || (isShort && allowsShort) else { return nil }
        let digits = isShort ? hex.map { "\($0)\($0)" }.joined() : hex
        guard let value = UInt32(digits.count == 6 ? digits + "ff" : digits, radix: 16) else { return nil }
        self.init(red: Double(value >> 24) / 255, green: Double(value >> 16 & 0xFF) / 255,
                  blue: Double(value >> 8 & 0xFF) / 255, alpha: Double(value & 0xFF) / 255)
    }

    private init(hue: Double, saturation: Double, lightness: Double, alpha: Double) {
        func channel(_ offset: Double) -> Double {
            let k = (offset + hue / 30).truncatingRemainder(dividingBy: 12)
            return lightness - saturation * min(lightness, 1 - lightness) * max(-1, min(k - 3, 9 - k, 1))
        }
        self.init(red: channel(0), green: channel(8), blue: channel(4), alpha: alpha)
    }

    private var bytes: [Int] { [red, green, blue].map { Int(($0 * 255).rounded()) } }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
    var hex: String {
        "#" + (bytes + (alpha < 1 ? [Int((alpha * 255).rounded())] : [])).map { String(format: "%02X", $0) }.joined()
    }
    var rgb: String { bytes.map(String.init).joined(separator: ", ") }

    var hsl: String {
        let high = max(red, green, blue), low = min(red, green, blue), range = high - low
        let lightness = (high + low) / 2
        guard range > 0 else { return "0, 0%, \(Int((lightness * 100).rounded()))%" }
        let saturation = range / (1 - abs(2 * lightness - 1))
        let sector = high == red ? (green - blue) / range : high == green ? (blue - red) / range + 2 : (red - green) / range + 4
        let hue = (sector * 60 + 360).truncatingRemainder(dividingBy: 360)
        return "\(Int(hue.rounded())), \(Int((saturation * 100).rounded()))%, \(Int((lightness * 100).rounded()))%"
    }
}
