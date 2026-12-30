import AppKit
import SwiftUI

/// The tape slides under a fixed needle. The part already pulled out is lit.
struct Tape: View, Animatable {
    var position: Double
    let scale: TapeScale
    var tint: Color = Theme.primary

    private static let band: CGFloat = 24

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let center = size.width / 2
            let start = max(-Self.band, center - position * scale.spacing)
            let pulled = CGRect(x: start, y: 0, width: center - start, height: Self.band)
            context.drawLayer { layer in
                layer.opacity = 0.24
                layer.fill(Path(roundedRect: pulled, cornerRadius: 4), with: .style(Theme.lit(tint)))
            }
            drawTicks(in: context, size: size)
        }
        // Runs off both sides of the tile, which clips it.
        .padding(.horizontal, -Theme.margin)
        .overlay(alignment: .top) {
            Capsule().fill(Theme.lit(Theme.orange)).frame(width: 3, height: Self.band + 4).offset(y: -2)
        }
        .frame(height: 40)
    }

    private func drawTicks(in context: GraphicsContext, size: CGSize) {
        let center = size.width / 2
        let reach = center / scale.spacing + 1
        let parts = scale.subdivisions
        let longest = Int(scale.position(of: Double(scale.limits.upperBound)).rounded(.up))
        let first = max(0, Int((position - reach) * Double(parts)))
        let last = min(longest * parts, Int((position + reach) * Double(parts)))
        guard first <= last else { return }
        for tick in first...last {
            let value = Double(tick) / Double(parts)
            let x = center + (value - position) * scale.spacing
            let isUnit = tick % parts == 0
            let isLabelled = isUnit && (tick / parts) % scale.labelStep == 0
            let fade = max(0, 1 - pow(abs(x - center) / center, 3))
            let height: CGFloat = isLabelled ? 14 : (isUnit ? 9 : 6)
            let color = value <= position + 0.001 ? tint : Theme.tertiary
            context.fill(Path(roundedRect: CGRect(x: x - 0.75, y: 0, width: 1.5, height: height), cornerRadius: 0.75),
                         with: .color(color.opacity(fade * (isLabelled ? 1 : 0.6))))
            if isLabelled {
                let label = Text(scale.label(at: tick / parts)).font(.islandCaption).foregroundStyle(Theme.secondary.opacity(fade))
                context.draw(label, at: CGPoint(x: x, y: size.height - 6))
            }
        }
    }
}

/// Tape you drag to set a length.
struct TapeDial: View {
    let seconds: Int
    let scale: TapeScale
    let label: String
    let set: (Int) -> Void
    let start: () -> Void
    @State private var drag: Drag?
    @State private var isHovering = false
    @State private var usesPointer = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Drag {
        var start: Int
        var position: Double
    }

    var body: some View {
        Tape(position: drag?.position ?? scale.position(of: Double(seconds)), scale: scale)
            .animation(drag != nil || reduceMotion ? nil : Theme.content, value: seconds)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isHovering || drag != nil ? Theme.raised : .clear).padding(-4)
            }
            .animation(Theme.content, value: isHovering)
            .contentShape(.rect)
            .help("Drag it, or use the arrow keys. Space starts it.")
            .onHover { hovering in
                isHovering = hovering
                hovering ? NSCursor.resizeLeftRight.set() : NSCursor.arrow.set()
            }
            .gesture(DragGesture(minimumDistance: 0).onChanged(follow).onEnded { _ in settle() })
            // Before the focus, or VoiceOver is not told that it is here.
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(TimerFormat.spoken(seconds))
            .accessibilityAddTraits(.isStaticText)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Start", start)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onChange(of: isFocused) { if !isFocused { usesPointer = false } }
            .overlay {
                if isFocused, !usesPointer {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Theme.secondary, lineWidth: 1.5).padding(-4)
                }
            }
            .onKeyPress(keys: [.leftArrow, .downArrow], phases: [.down, .repeat]) { _ in step(-1) }
            .onKeyPress(keys: [.rightArrow, .upArrow], phases: [.down, .repeat]) { _ in step(1) }
            .onKeyPress(keys: [.space, .return], phases: .down) { _ in start(); return .handled }
    }

    private func follow(_ gesture: DragGesture.Value) {
        usesPointer = true
        isFocused = true
        let start = drag?.start ?? seconds
        let position = scale.position(from: start, draggedBy: gesture.translation.width)
        drag = Drag(start: start, position: position)
        let next = scale.snapped(position, keeping: start)
        guard next != seconds else { return }
        set(next)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func settle() {
        withAnimation(reduceMotion ? nil : Theme.content) { drag = nil }
    }

    @discardableResult
    private func step(_ steps: Int) -> KeyPress.Result {
        usesPointer = false
        set(scale.stepped(seconds, by: steps))
        return .handled
    }
}
