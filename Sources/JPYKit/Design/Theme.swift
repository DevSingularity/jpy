import SwiftUI

/// The rules live in docs/DESIGN.md. Views use these tokens, never raw values.
enum Theme {
    // Ink. The island is pure black so it disappears into the camera housing.
    static let ink = Color.black
    static let raised = Color.white.opacity(0.09)
    static let raisedHover = Color.white.opacity(0.16)
    static let track = Color.white.opacity(0.16)
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.64)
    static let tertiary = Color.white.opacity(0.5)

    // Signals. One per activity, flat, used for state and data only.
    static let red = Color(hex: 0xFF6259)
    static let orange = Color(hex: 0xFF9F2E)
    static let yellow = Color(hex: 0xFFD43B)
    static let green = Color(hex: 0x3DDC84)
    static let cyan = Color(hex: 0x5CD3F5)
    static let blue = Color(hex: 0x6EA8FF)
    static let violet = Color(hex: 0xB9A5FF)
    static let brand = Color(hex: 0xFF6B2C)

    // Light. One source, straight above, one hue at a time. See docs/DESIGN.md.
    /// Tile surface: barely brighter at the top edge.
    static let surface = LinearGradient(gradient: Gradient(colors: [.white.opacity(0.125), .white.opacity(0.075)]), startPoint: .top, endPoint: .bottom)
    /// The lit rim of a tile, gone by a third of the way down.
    static let rim = LinearGradient(stops: [.init(color: .white.opacity(0.17), location: 0), .init(color: .white.opacity(0.03), location: 0.35)],
                                    startPoint: .top, endPoint: .bottom)

    /// For bars, rings and graph areas. Same hue, brighter where the light hits.
    static func lit(_ tint: Color) -> some ShapeStyle {
        .linearGradient(Gradient(colors: [tint, tint.opacity(0.62)]).colorSpace(.perceptual), startPoint: .top, endPoint: .bottom)
    }

    /// A faint pool of an activity's colour behind its hero. At most one per tile.
    static func glow(_ tint: Color) -> some ShapeStyle {
        .radialGradient(Gradient(colors: [tint.opacity(0.2), tint.opacity(0.07), .clear]).colorSpace(.perceptual),
                       center: .topLeading, startRadius: 0, endRadius: 220)
    }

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
    static let open = Animation.spring(response: 0.42, dampingFraction: 0.8)
    /// For people who prefer no give at all.
    static let calm = Animation.easeOut(duration: 0.22)
    static let close = Animation.spring(response: 0.34, dampingFraction: 1)
    static let content = Animation.easeOut(duration: 0.18)
    /// Long enough for `close` to settle before the window shrinks.
    static let settle: Double = 0.5
}

extension Font {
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
