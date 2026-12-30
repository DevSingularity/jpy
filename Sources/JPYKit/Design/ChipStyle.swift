import SwiftUI

/// Hover, press and disabled for small custom controls.
struct ChipStyle: ButtonStyle {
    var fill = Theme.raised
    var hover = Theme.raisedHover
    var radius: CGFloat = 12

    func makeBody(configuration: Configuration) -> some View {
        Chrome(configuration: configuration, style: self)
    }

    private struct Chrome: View {
        let configuration: Configuration
        let style: ChipStyle
        @State private var isHovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
            configuration.label
                .background(isHovering ? style.hover : style.fill, in: shape)
                .contentShape([.interaction, .focusEffect], shape)
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : Theme.disabled)
                .onHover { isHovering = $0 }
                .animation(Theme.content, value: isHovering)
        }
    }
}

/// Brings back what was just removed. The same everywhere, beside the icons of a tile.
struct UndoButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text("Undo").font(.islandCaption).fixedSize().padding(.horizontal, 10).frame(height: 24) }
            .buttonStyle(ChipStyle())
            .padding(.trailing, 4)
            .help(help)
    }
}
