import AppKit
import SwiftUI

/// An sRGB colour, each part 0...1.
struct PickedColor: Codable, Hashable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    init?(_ color: NSColor) {
        guard let color = color.usingColorSpace(.sRGB) else { return nil }
        func clamp(_ part: CGFloat) -> Double { min(max(Double(part), 0), 1) }
        self.init(red: clamp(color.redComponent), green: clamp(color.greenComponent), blue: clamp(color.blueComponent))
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    private var bytes: [Int] { [red, green, blue].map { Int(($0 * 255).rounded()) } }

    /// Hue in degrees, the rest in percent.
    var hsl: (hue: Int, saturation: Int, lightness: Int) {
        let high = max(red, green, blue), low = min(red, green, blue), span = high - low
        let lightness = (high + low) / 2
        guard span > 0 else { return (0, 0, Int((lightness * 100).rounded())) }
        let sector = switch high {
        case red: (green - blue) / span + (green < blue ? 6 : 0)
        case green: (blue - red) / span + 2
        default: (red - green) / span + 4
        }
        let saturation = span / (1 - abs(2 * lightness - 1))
        return (Int((sector * 60).rounded()) % 360, Int((saturation * 100).rounded()), Int((lightness * 100).rounded()))
    }

    /// How well one can be read on the other, from 1 to 21, as the web guidelines (WCAG 2) count it.
    func contrast(with other: PickedColor) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    private var luminance: Double {
        // As it is copied, so the answer fits the text people paste.
        let linear = bytes.map { Double($0) / 255 }.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    /// Short enough for a tile. Copying always gives the full text.
    func summary(in format: ColorFormat) -> String {
        guard format == .swiftUI else { return text(in: format) }
        return String(format: "%.2f, %.2f, %.2f", locale: Locale(identifier: "en_US_POSIX"), red, green, blue)
    }

    func text(in format: ColorFormat) -> String {
        switch format {
        case .hex: return "#" + bytes.map { String(format: "%02X", $0) }.joined()
        case .rgb: return "rgb(\(bytes.map(String.init).joined(separator: ", ")))"
        case .hsl:
            let hsl = hsl
            return "hsl(\(hsl.hue), \(hsl.saturation)%, \(hsl.lightness)%)"
        case .swiftUI: return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", locale: Locale(identifier: "en_US_POSIX"), red, green, blue)
        }
    }
}

/// What a contrast is good for.
struct ContrastGrade: Equatable {
    let ratio: Double

    /// Cut, not rounded: 4.49 is not enough.
    var number: String { ((ratio * 10).rounded(.down) / 10).formatted(.number.precision(.fractionLength(1))) }

    var verdict: String {
        switch ratio {
        case 7...: "Easy to read"
        case 4.5...: "Fine for text"
        case 3...: "Large text only"
        default: "Hard to read"
        }
    }
}

enum ColorFormat: String, Codable, CaseIterable {
    case hex = "HEX", rgb = "RGB", hsl = "HSL", swiftUI = "SwiftUI"

    var next: ColorFormat {
        let all = Self.allCases
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }
}
