import AppKit
import SwiftUI

/// A colour people can choose: one of ours, the one macOS uses, or any other.
enum Pigment: Hashable, RawRepresentable, Codable {
    case mac
    case hue(Hue)
    case custom(UInt32)

    init?(rawValue: String) {
        if rawValue == "mac" { self = .mac }
        else if let hue = Hue(rawValue: rawValue) { self = .hue(hue) }
        else if rawValue.count == 7, rawValue.first == "#", rawValue.dropFirst().allSatisfy(\.isHexDigit), let hex = UInt32(rawValue.dropFirst(), radix: 16) { self = .custom(hex) }
        else { return nil }
    }

    var rawValue: String {
        switch self {
        case .mac: "mac"
        case .hue(let hue): hue.rawValue
        case .custom(let hex): String(format: "#%06X", hex)
        }
    }

    init(_ color: Color) {
        let color = NSColor(color).usingColorSpace(.sRGB) ?? .white
        let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { UInt32((min(max($0, 0), 1) * 255).rounded()) }
        self = .custom(parts[0] << 16 | parts[1] << 8 | parts[2])
    }

    /// As chosen, before it is made readable.
    var color: Color {
        switch self {
        case .mac: Color(nsColor: .controlAccentColor)
        case .hue(let hue): Color(hex: hue.hex)
        case .custom(let hex): Color(hex: hex)
        }
    }
}

enum Hue: String, CaseIterable {
    case red, orange, yellow, green, cyan, blue, violet, brand

    var hex: UInt32 {
        switch self {
        case .red: 0xFF6259
        case .orange: 0xFF9F2E
        case .yellow: 0xFFD43B
        case .green: 0x3DDC84
        case .cyan: 0x5CD3F5
        case .blue: 0x6EA8FF
        case .violet: 0xB9A5FF
        case .brand: 0xFF6B2C
        }
    }

    /// These say that something needs attention, so they stay whatever people choose.
    var isWarning: Bool { self == .red || self == .orange }
}

/// Which colours the signals have.
struct Palette: Hashable {
    enum Source: Hashable { case own, one(Pigment), none }

    var source = Source.own
    var changes: [ActivityID: Pigment] = [:]

    /// The colour a component is known by. nil for those that are white by design.
    func identity(of activity: ActivityID) -> Color? {
        guard let hue = activity.hue else { return nil }
        return shared ?? changes[activity]?.color ?? Color(hex: hue.hex)
    }

    var shared: Color? {
        switch source {
        case .own: nil
        case .one(let pigment): pigment.color
        case .none: .white
        }
    }
}

/// A colour from `Theme`, looked up where it is drawn. Inside a component its own hue is its identity and follows the palette.
/// Red and orange from anywhere else are warnings and do not.
struct Signal: ShapeStyle, Hashable {
    enum Kind: Hashable { case hue(Hue), identity(ActivityID) }

    let kind: Kind

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let light = color(environment.palette, in: environment.component, environment).resolve(in: environment)
        return light.readable(on: environment.surface)
    }

    private func color(_ palette: Palette, in component: ActivityID?, _ environment: EnvironmentValues) -> Color {
        switch kind {
        case .identity(let activity): return palette.identity(of: activity) ?? .white
        case .hue(let hue):
            let own = Color(hex: hue.hex)
            guard let component else { return hue.isWarning ? own : palette.shared ?? own }
            guard let identity = palette.identity(of: component), let usual = component.hue else { return own }
            if hue == usual { return identity }
            // A warning in the colour someone gave everything would not be seen.
            guard hue.isWarning, identity != Color(hex: usual.hex), identity.resolve(in: environment).isClose(to: own.resolve(in: environment)) else { return own }
            return Color(hex: (hue == .orange ? Hue.red : .orange).hex)
        }
    }
}

extension AppearanceOptions.Surface {
    var color: Color { self == .black ? .black : Color(hex: 0x242426) }
    /// White at the top and the bottom of a tile.
    var tile: (top: Double, bottom: Double) { self == .black ? (0.125, 0.075) : (0.11, 0.065) }
    var glow: Double { self == .black ? 0.2 : 0.12 }

    /// How light a signal has to be for 4.5:1 on the lightest part of a tile, and on a selected tab.
    var leastLuminance: Double { self == .black ? 0.28 : 0.42 }
}

extension Color.Resolved {
    /// WCAG 2.
    var luminance: Double { 0.2126 * Double(linearRed) + 0.7152 * Double(linearGreen) + 0.0722 * Double(linearBlue) }

    /// Brighter first, which keeps the colour, and mixed with white only as far as it still has to go.
    func readable(on surface: AppearanceOptions.Surface) -> Color.Resolved {
        let least = surface.leastLuminance
        guard luminance < least else { return self }
        let strongest = Double(max(linearRed, linearGreen, linearBlue))
        let gain = strongest > 0 ? min(1 / strongest, least / luminance) : 1
        var result = self
        (result.linearRed, result.linearGreen, result.linearBlue) = (linearRed * Float(gain), linearGreen * Float(gain), linearBlue * Float(gain))
        let missing = result.luminance < least ? Float((least - result.luminance) / (1 - result.luminance)) : 0
        func mixed(_ value: Float) -> Float { value + (1 - value) * missing }
        (result.linearRed, result.linearGreen, result.linearBlue) = (mixed(result.linearRed), mixed(result.linearGreen), mixed(result.linearBlue))
        return result
    }

    func isClose(to other: Color.Resolved) -> Bool {
        let distance = [(red, other.red), (green, other.green), (blue, other.blue)].map { ($0.0 - $0.1) * ($0.0 - $0.1) }.reduce(0, +)
        return distance < 0.08
    }
}

// MARK: Where it is drawn

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette() }
private struct ComponentKey: EnvironmentKey { static let defaultValue: ActivityID? = nil }
private struct LettersKey: EnvironmentKey { static let defaultValue = AppearanceOptions.Letters.rounded }
private struct SurfaceKey: EnvironmentKey { static let defaultValue = AppearanceOptions.Surface.black }

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
    /// The component being drawn. nil for what belongs to jpy itself.
    var component: ActivityID? {
        get { self[ComponentKey.self] }
        set { self[ComponentKey.self] = newValue }
    }
    var surface: AppearanceOptions.Surface {
        get { self[SurfaceKey.self] }
        set { self[SurfaceKey.self] = newValue }
    }
    /// For AppKit. SwiftUI text follows `fontDesign`.
    var letters: AppearanceOptions.Letters {
        get { self[LettersKey.self] }
        set { self[LettersKey.self] = newValue }
    }
}

extension View {
    /// Colours and letters for everything inside. The surface is separate, because it depends on the display.
    func appearance(_ options: AppearanceOptions) -> some View {
        environment(\.palette, options.palette).environment(\.letters, options.letters).fontDesign(options.letters.design)
    }

    /// For what jpy draws outside the notch.
    func appearance(_ options: AppearanceOptions, hasCamera: Bool) -> some View {
        appearance(options).environment(\.surface, hasCamera ? .black : options.surface)
    }
}

extension NSTextView {
    /// The caret and the selection in a component's colour. AppKit does not know the environment.
    func setSignal(_ tint: Color, in environment: EnvironmentValues) {
        let color = NSColor(Color(tint.resolve(in: environment)))
        guard insertionPointColor != color else { return }
        insertionPointColor = color
        selectedTextAttributes = [.backgroundColor: color.withAlphaComponent(0.28), .foregroundColor: NSColor.white]
        needsDisplay = true
    }
}

extension AppearanceOptions.Letters {
    var design: Font.Design {
        switch self {
        case .rounded: .rounded
        case .standard: .default
        }
    }

    var system: NSFontDescriptor.SystemDesign {
        switch self {
        case .rounded: .rounded
        case .standard: .default
        }
    }

    func font(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .medium)
        return base.fontDescriptor.withDesign(system).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }
}
