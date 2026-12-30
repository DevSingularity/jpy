import AppKit
import SwiftUI

/// The rules live in docs/DESIGN.md. Views use these tokens, never raw values.
enum Theme {
    // Ink. The island is pure black so it disappears into the camera housing. Other displays may have graphite.
    static let ink = Color(Ink())
    static let raised = white(0.09, increased: 0.2)
    static let raisedHover = white(0.16, increased: 0.32)
    static let track = white(0.16, increased: 0.36)
    static let primary = Color.white
    static let secondary = Color(Strength.secondary)
    /// Never on a hovered control on a tile, where it falls below 4.5 to 1.
    static let tertiary = Color(Strength.tertiary)
    /// Opacity of what cannot be used now. Still readable.
    static let disabled = 0.55

    // Signals. One per activity, flat, used for state and data only. People can change them, see `Palette`.
    static let red = signal(.red)
    static let orange = signal(.orange)
    static let yellow = signal(.yellow)
    static let green = signal(.green)
    static let cyan = signal(.cyan)
    static let blue = signal(.blue)
    static let violet = signal(.violet)
    static let brand = signal(.brand)

    // Light. One source, straight above, one hue at a time. See docs/DESIGN.md.
    /// Tile surface: barely brighter at the top edge.
    static let surface = TileSurface()
    /// The lit rim of a tile, gone by a third of the way down.
    static let rim = LinearGradient(stops: [.init(color: white(0.17, increased: 0.5), location: 0), .init(color: white(0.03, increased: 0.5), location: 0.35)],
                                    startPoint: .top, endPoint: .bottom)

    /// For bars, rings and graph areas. Same hue, brighter where the light hits.
    static func lit(_ tint: Color) -> some ShapeStyle {
        .linearGradient(Gradient(colors: [tint, tint.opacity(0.62)]).colorSpace(.perceptual), startPoint: .top, endPoint: .bottom)
    }

    /// Set only by tests.
    @TaskLocal static var forcedContrast: Bool?

    /// White at a strength, and at another one with Increase Contrast. Asked at drawing time, so a change shows without a restart.
    private static func white(_ opacity: Double, increased: Double) -> Color { Color(nsColor: nsWhite(opacity, increased: increased)) }

    fileprivate static func nsWhite(_ opacity: Double, increased: Double) -> NSColor {
        NSColor(name: nil) { _ in NSColor(white: 1, alpha: hasMoreContrast ? increased : opacity) }
    }

    fileprivate static var hasMoreContrast: Bool { forcedContrast ?? NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

    private static func signal(_ hue: Hue) -> Color { Color(Signal(kind: .hue(hue))) }

    /// A faint pool of an activity's colour behind its hero. At most one per tile.
    static func glow(_ tint: Color) -> some ShapeStyle { Glow(tint: tint) }

    // Shape. Inner radius = panel radius minus margin, so corners stay concentric.
    static let panelRadius: CGFloat = 34
    static let margin: CGFloat = 14
    static let tileRadius: CGFloat = 20
    static let gap: CGFloat = 10

    static let panelWidth: CGFloat = 640
    /// Space an activity gets, below the header.
    static let contentHeight: CGFloat = 156
    static let halfWidth: CGFloat = (panelWidth - margin * 2 - gap) / 2
    static let tallContentHeight: CGFloat = 372
    static let fullWidth: CGFloat = panelWidth - margin * 2

    // Motion. Opening has a little give, closing has none.
    static let open = Animation.spring(response: 0.42, dampingFraction: 1)
    /// For people who prefer no give at all.
    static let calm = Animation.easeOut(duration: 0.22)
    static let close = Animation.spring(response: 0.34, dampingFraction: 1)
    /// Instant with Reduce Motion, so numbers swap instead of rolling.
    static var content: Animation { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .linear(duration: 0.01) : .easeOut(duration: 0.18) }
    /// Long enough for `close` to settle before the window shrinks.
    static let settle: Double = 0.5
}

/// White text that is a little stronger on a lighter surface.
struct Strength: ShapeStyle, Hashable {
    private let black: Double, graphite: Double, increased: Double

    static let secondary = Strength(black: 0.64, graphite: 0.76, increased: 0.88)
    static let tertiary = Strength(black: 0.55, graphite: 0.67, increased: 0.78)

    /// For AppKit, which draws on tiles only.
    var nsColor: NSColor { Theme.nsWhite(black, increased: increased) }

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        // Asked for, so a change of Increase Contrast draws again.
        _ = environment.colorSchemeContrast
        // Resolved here for every text on screen, so without the way through a dynamic NSColor.
        return .init(red: 1, green: 1, blue: 1, opacity: Float(Theme.hasMoreContrast ? increased : environment.surface == .black ? black : graphite))
    }
}

private struct Ink: ShapeStyle, Hashable {
    func resolve(in environment: EnvironmentValues) -> Color.Resolved { environment.surface.color.resolve(in: environment) }
}

struct TileSurface: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> LinearGradient {
        let light = environment.surface.tile
        return LinearGradient(colors: [.white.opacity(light.top), .white.opacity(light.bottom)], startPoint: .top, endPoint: .bottom)
    }
}

private struct Glow: ShapeStyle {
    let tint: Color

    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        let strength = environment.surface.glow
        return .radialGradient(Gradient(colors: [tint.opacity(strength), tint.opacity(strength * 0.35), .clear]).colorSpace(.perceptual),
                               center: .topLeading, startRadius: 0, endRadius: 220)
    }
}

extension Font {
    /// The one fact of a tile that has a whole page.
    static let islandDisplay = Font.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit()
    static let islandHero = Font.system(size: 38, weight: .semibold, design: .rounded).monospacedDigit()
    static let islandValue = Font.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit()
    static let islandTitle = Font.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit()
    static let islandBody = Font.system(size: 12, weight: .medium, design: .rounded).monospacedDigit()
    static let islandCaption = Font.system(size: 11, weight: .medium, design: .rounded).monospacedDigit()
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
