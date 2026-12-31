import SwiftUI

/// The displays of a scene with its windows on them, to tell two scenes apart at a glance.
struct SceneDiagram: View {
    let scene: WindowScene
    var size = CGSize(width: 40, height: 20)
    var fill: AnyShapeStyle = AnyShapeStyle(Theme.secondary)
    var outline: Color = Theme.tertiary

    var body: some View {
        let all = scene.displays.map(\.frame).reduce(scene.displays.first?.frame ?? .zero) { $0.union($1) }
        let scale = min(size.width / max(all.width, 1), size.height / max(all.height, 1))
        ZStack(alignment: .topLeading) {
            ForEach(Array(scene.displays.enumerated()), id: \.offset) { _, display in
                let frame = place(display.frame, in: all, scale).insetBy(dx: 0.5, dy: 0.5), shape = RoundedRectangle(cornerRadius: max(2, frame.height / 7), style: .continuous)
                ZStack(alignment: .topLeading) {
                    // The front one comes first in the list and is drawn last.
                    ForEach(Array(windows(on: display).enumerated().reversed()), id: \.offset) { _, window in
                        let window = place(window, in: display.frame, scale)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(fill)
                            .overlay { RoundedRectangle(cornerRadius: 1.5, style: .continuous).strokeBorder(.black.opacity(0.55), lineWidth: 0.75) }
                            .frame(width: window.width, height: window.height)
                            .offset(x: window.minX, y: window.minY)
                    }
                }
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                .clipShape(shape)
                .overlay { shape.strokeBorder(outline, lineWidth: 1) }
                .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: all.width * scale, height: all.height * scale, alignment: .topLeading)
        .frame(width: size.width, height: size.height)
        // Left is left on a display, also where text runs from the right.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func windows(on display: SceneDisplay) -> [CGRect] {
        scene.windows.map(\.frame).filter { $0.intersects(display.frame) }
    }

    private func place(_ rect: CGRect, in area: CGRect, _ scale: CGFloat) -> CGRect {
        CGRect(x: (rect.minX - area.minX) * scale, y: (rect.minY - area.minY) * scale, width: max(rect.width * scale, 2), height: max(rect.height * scale, 2))
    }
}
