import SwiftUI

/// Hangs from the top edge: small outward flares above, large round corners below. Floating, all four corners are round.
struct NotchShape: Shape {
    var flare: CGFloat
    var radius: CGFloat
    var isFloating = false

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { flare = newValue.first; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        if isFloating { return Path(roundedRect: rect, cornerRadius: min(radius, rect.height / 2, rect.width / 2), style: .continuous) }
        let f = min(flare, rect.width / 4)
        let r = max(0, min(radius, rect.height - f, (rect.width - f * 2) / 2))
        let left = rect.minX + f, right = rect.maxX - f
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + f), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.maxY - r))
        path.addArc(center: CGPoint(x: left + r, y: rect.maxY - r), radius: r,
                    startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: right - r, y: rect.maxY))
        path.addArc(center: CGPoint(x: right - r, y: rect.maxY - r), radius: r,
                    startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        path.addLine(to: CGPoint(x: right, y: rect.minY + f))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
