import SwiftUI

/// Hover and press for the small custom controls in Timer and Calendar.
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

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
            configuration.label
                .background(isHovering ? style.hover : style.fill, in: shape)
                .contentShape(shape)
                .opacity(configuration.isPressed ? 0.6 : 1)
                .onHover { isHovering = $0 }
                .animation(Theme.content, value: isHovering)
        }
    }
}
