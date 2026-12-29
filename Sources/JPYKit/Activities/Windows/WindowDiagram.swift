import SwiftUI

/// A small display with the window drawn where the action puts it, using the same geometry.
struct WindowDiagram: View {
    let action: WindowAction
    var size = CGSize(width: 36, height: 23)
    var fill: AnyShapeStyle = AnyShapeStyle(Theme.secondary)
    var outline: Color = Theme.tertiary

    private var inset: CGFloat { max(2, (size.height / 11).rounded()) }
    private var radius: CGFloat { max(3, size.height / 6) }

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(outline, lineWidth: 1)
            .overlay(alignment: .topLeading) { content.padding(inset) }
            .frame(width: size.width, height: size.height)
            .accessibilityHidden(true)
    }

    private var inner: CGRect { CGRect(x: 0, y: 0, width: size.width - inset * 2, height: size.height - inset * 2) }

    @ViewBuilder
    private var content: some View {
        switch action {
        case .nextDisplay: glyph("arrow.right")
        case .restore: glyph("arrow.uturn.backward")
        default:
            let rect = action.unitRect.map { CGRect(x: inner.width * $0.minX, y: inner.height * $0.minY, width: inner.width * $0.width, height: inner.height * $0.height) }
                ?? inner.insetBy(dx: inner.width * 0.22, dy: inner.height * 0.2)
            RoundedRectangle(cornerRadius: max(1, radius - inset), style: .continuous)
                .fill(fill)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        }
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size.height * 0.46, weight: .bold))
            .foregroundStyle(fill)
            .frame(width: inner.width, height: inner.height)
    }
}
