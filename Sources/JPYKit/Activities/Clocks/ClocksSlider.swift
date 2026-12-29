import SwiftUI

struct ClocksSlider: View {
    let offsetMinutes: Int
    var compact = false
    let onChange: (Double) -> Void
    let onStep: (Int) -> Void

    @State private var isHovering = false
    @State private var isDragging = false
    @FocusState private var isFocused: Bool

    private let maxMinutes = Double(ClockMath.maxOffsetMinutes)

    var body: some View {
        HStack(spacing: compact ? 6 : 8) {
            Text("-24h")
                .font(.islandCaption)
                .foregroundStyle(Theme.tertiary)
                .frame(width: compact ? 28 : 30, alignment: .leading)

            track
                .frame(height: compact ? 18 : 20)

            Text("+24h")
                .font(.islandCaption)
                .foregroundStyle(Theme.tertiary)
                .frame(width: compact ? 30 : 32, alignment: .trailing)
        }
    }

    private var track: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let midX = width / 2
            let fraction = (Double(offsetMinutes) + maxMinutes) / (maxMinutes * 2)
            let thumbX = min(max(fraction * width, 0), width)
            let trackHeight: CGFloat = isHovering || isDragging ? 6 : 4
            let thumbSize: CGFloat = isDragging ? 14 : (isHovering || isFocused ? 12 : 10)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.track)
                    .frame(height: trackHeight)

                // Quarter-day reference ticks (-12h, Now, +12h).
                ForEach([0.25, 0.5, 0.75], id: \.self) { mark in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(mark == 0.5 ? Theme.secondary : Theme.tertiary.opacity(0.6))
                        .frame(width: mark == 0.5 ? 1.5 : 1, height: mark == 0.5 ? 10 : 6)
                        .position(x: width * mark, y: proxy.size.height / 2)
                }

                if offsetMinutes != 0 {
                    let start = min(midX, thumbX)
                    let span = max(abs(thumbX - midX), 2)
                    Capsule()
                        .fill(Theme.lit(Theme.violet))
                        .frame(width: span, height: trackHeight)
                        .position(x: start + span / 2, y: proxy.size.height / 2)
                }

                Circle()
                    .fill(offsetMinutes == 0 ? Theme.primary : Theme.violet)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.black.opacity(0.35), lineWidth: 1)
                    }
                    .overlay {
                        if isFocused {
                            Circle()
                                .strokeBorder(Theme.violet, lineWidth: 2)
                                .padding(-3)
                        }
                    }
                    .position(x: thumbX, y: proxy.size.height / 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .onHover { isHovering = $0 }
            .animation(Theme.content, value: isHovering)
            .animation(Theme.content, value: isDragging)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        let ratio = min(max(value.location.x / width, 0), 1)
                        let minutes = (ratio * 2 - 1) * maxMinutes
                        onChange(minutes)
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(.leftArrow) { onStep(-ClockMath.snapStepMinutes); return .handled }
            .onKeyPress(.rightArrow) { onStep(ClockMath.snapStepMinutes); return .handled }
            .accessibilityElement()
            .accessibilityLabel("Plan call time offset")
            .accessibilityValue(ClockMath.offsetSummary(minutes: offsetMinutes))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onStep(ClockMath.snapStepMinutes)
                case .decrement: onStep(-ClockMath.snapStepMinutes)
                @unknown default: break
                }
            }
        }
    }
}
