import SwiftUI

struct SystemAreaGraph: View {
    let history: [Double?]
    let peak: Double

    let tint: Color
    var sampleCapacity = SystemSeries.capacity

    var body: some View {
        Canvas { context, size in
            let bottom = size.height - 2
            let top = 2.0
            let capacity = max(history.count, sampleCapacity)
            let start = capacity - history.count
            let dx = max(0, size.width - 4) / Double(capacity - 1)
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: bottom))
            baseline.addLine(to: CGPoint(x: size.width, y: bottom))
            context.stroke(baseline, with: .color(Theme.track))

            for segment in history.enumerated().split(whereSeparator: { $0.element == nil }) {
                let points = segment.compactMap { index, value in
                    value.map {
                        CGPoint(x: 2 + Double(start + index) * dx,
                                y: bottom - (bottom - top) * min($0 / peak, 1))
                    }
                }
                guard let first = points.first, let last = points.last else { continue }
                if points.count == 1 {
                    context.fill(Path(ellipseIn: CGRect(x: first.x - 2, y: first.y - 2, width: 4, height: 4)),
                                 with: .color(tint))
                } else {
                    var line = Path()
                    line.addLines(points)
                    var area = line
                    area.addLine(to: CGPoint(x: last.x, y: bottom))
                    area.addLine(to: CGPoint(x: first.x, y: bottom))
                    area.closeSubpath()
                    let gradient = Gradient(colors: [tint.opacity(0.42), tint.opacity(0.04)]).colorSpace(.perceptual)
                    context.fill(area, with: .style(.linearGradient(gradient, startPoint: .top, endPoint: .bottom)))
                    context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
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
