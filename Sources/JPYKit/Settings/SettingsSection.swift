import SwiftUI

enum SettingsSection: Hashable, Identifiable {
    case general, appearance, library, pages, setups, connections, search, shortcuts, alerts, about
    case component(ActivityID)

    static let main: [SettingsSection] = [.general, .appearance, .library, .pages, .setups, .connections, .search, .shortcuts, .alerts, .about]

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .library: "Library"
        case .pages: "Pages"
        case .setups: "Setups"
        case .connections: "Connections"
        case .search: "Search"
        case .shortcuts: "Shortcuts"
        case .alerts: "Alerts"
        case .about: "About"
        case .component(let activity): activity.title
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "paintpalette.fill"
        case .library: "square.grid.2x2.fill"
        case .pages: "rectangle.split.2x1.fill"
        case .setups: "square.stack.fill"
        case .connections: "link"
        case .search: "magnifyingglass"
        case .shortcuts: "keyboard.fill"
        case .alerts: "speaker.wave.2.fill"
        case .about: "info"
        case .component(let activity): activity.symbol
        }
    }

    var tint: Color {
        switch self {
        case .general, .about: Color(hex: 0xA7ADB5)
        case .appearance: Theme.cyan
        case .library: Theme.brand
        case .pages: Theme.blue
        case .setups: Theme.violet
        case .connections: Theme.green
        case .search: Theme.yellow
        case .shortcuts: Theme.orange
        case .alerts: Theme.red
        case .component(let activity): activity.tint
        }
    }
}

/// Dark symbol on the component's own colour, readable in light and dark.
struct SettingsIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 20

    init(_ section: SettingsSection, size: CGFloat = 20) {
        (symbol, tint, self.size) = (section.symbol, section.tint, size)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        Image(systemName: symbol)
            .symbolRenderingMode(.monochrome)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .foregroundStyle(.black.opacity(0.82))
            .frame(width: size * 0.6, height: size * 0.6)
            .frame(width: size, height: size)
            .background(Theme.lit(tint).opacity(1), in: shape)
            .background(.white, in: shape)
            // White tiles need an edge on a light sidebar.
            .overlay { shape.strokeBorder(.black.opacity(0.14), lineWidth: 0.5) }
            .accessibilityHidden(true)
    }
}
