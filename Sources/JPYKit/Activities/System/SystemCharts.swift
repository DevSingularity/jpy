import SwiftUI

/// Shapes, not a Canvas. A Canvas draws on the graphics processor, which holds 40 MB for a second after every update.
struct SystemAreaGraph: View {
    let history: [Double?]
    let peak: Double

    let tint: Color
    var sampleCapacity = SystemSeries.capacity

    var body: some View {
        let trend = SystemTrend(history: history, peak: peak, capacity: sampleCapacity)
        ZStack(alignment: .bottom) {
            Theme.track.frame(height: 1).padding(.bottom, 1.5)
            trend.area.fill(.linearGradient(Gradient(colors: [tint.opacity(0.42), tint.opacity(0.04)]).colorSpace(.perceptual),
                                            startPoint: .top, endPoint: .bottom))
            trend.line.stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .clipped()
    }
}

/// The latest reading is always at the right edge. A missing one leaves a gap.
struct SystemTrend {
    let history: [Double?]
    let peak: Double
    let capacity: Int

    private static let inset = 2.0

    func segments(in size: CGSize) -> [[CGPoint]] {
        let places = max(history.count, capacity), start = places - history.count
        let step = max(0, size.width - Self.inset * 2) / Double(max(places - 1, 1))
        let height = max(0, size.height - Self.inset * 2)
        return history.enumerated().split { $0.element == nil }.map { segment in
            let points = segment.compactMap { index, value in
                value.map { CGPoint(x: Self.inset + Double(start + index) * step, y: Self.inset + height * (1 - min($0 / peak, 1))) }
            }
            // A reading covers the time since the one before, so one alone is a short line.
            return points.count == 1 ? [CGPoint(x: max(Self.inset, points[0].x - step), y: points[0].y)] + points : points
        }
    }

    var line: some Shape {
        Outline { size in
            var path = Path()
            segments(in: size).forEach { path.addLines($0) }
            return path
        }
    }

    var area: some Shape {
        Outline { size in
            var path = Path()
            for points in segments(in: size) {
                let bottom = size.height - Self.inset
                path.addLines(points + [CGPoint(x: points[points.count - 1].x, y: bottom), CGPoint(x: points[0].x, y: bottom)])
                path.closeSubpath()
            }
            return path
        }
    }

    /// The frame it gets, not the bounds of the path, so the gradient always spans the whole graph.
    private struct Outline: Shape {
        let make: @Sendable (CGSize) -> Path
        func path(in rect: CGRect) -> Path { make(rect.size) }
    }
}

struct SystemMemoryBar: View {
    let memory: SystemMemory
    let tint: Color

    private var parts: [(title: String, bytes: UInt64, tint: Color)] {
        [
            ("App", memory.app, tint),
            ("Wired", memory.wired, tint.opacity(0.72)),
            ("Compressed", memory.compressed, tint.opacity(0.50))
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    ForEach(parts, id: \.title) { part in
                        Rectangle()
                            .fill(part.tint)
                            .frame(width: proxy.size.width * Double(part.bytes) / max(Double(memory.total), memory.used))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.track)
                .clipShape(.capsule)
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            HStack(spacing: 8) {
                ForEach(parts, id: \.title) { part in
                    HStack(spacing: 3) {
                        Circle().fill(part.tint).frame(width: 5, height: 5)
                        Text(part.title)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(part.title), \(SystemValueText.bytes(Double(part.bytes)).label)")
                    .help("\(part.title) \(SystemValueText.bytes(Double(part.bytes)).label)")
                }
                Spacer(minLength: 0)
            }
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
        }
    }
}
