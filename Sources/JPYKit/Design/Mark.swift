import SwiftUI

/// A lowercase j whose dot is the notch.
struct Mark: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        let transform = CGAffineTransform(translationX: rect.midX - 50 * s, y: rect.midY - 50 * s).scaledBy(x: s, y: s)
        var stem = Path()
        stem.move(to: CGPoint(x: 62, y: 45))
        stem.addLine(to: CGPoint(x: 62, y: 62))
        stem.addArc(center: CGPoint(x: 43, y: 62), radius: 19, startAngle: .degrees(0), endAngle: .degrees(140), clockwise: false)
        var path = stem.strokedPath(.init(lineWidth: 17, lineCap: .round, lineJoin: .round))
        path.addRoundedRect(in: CGRect(x: 20, y: 9, width: 60, height: 19), cornerSize: .init(width: 9.5, height: 9.5))
        return path.applying(transform)
    }
}

struct AppIcon: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 185, style: .continuous)
            .fill(Theme.brand)
            .frame(width: 824, height: 824)
            .overlay { Mark().fill(.black).frame(width: 560, height: 560) }
            .frame(width: 1024, height: 1024)
    }
}
