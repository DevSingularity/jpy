import AppKit
import SwiftUI

/// The tape slides under a fixed needle. Ticks up to the needle take the tint, like tape pulled out.
struct Tape: View, Animatable {
    var position: Double
    let scale: TapeScale
    var tint: Color = Theme.primary

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let center = size.width / 2
            let reach = center / scale.spacing + 1
            let parts = scale.subdivisions
            let longest = Int(scale.position(of: Double(Countdown.longest)).rounded(.up))
            let first = max(0, Int((position - reach) * Double(parts)))
            let last = min(longest * parts, Int((position + reach) * Double(parts)))
            guard first <= last else { return }
            for tick in first...last {
                let value = Double(tick) / Double(parts)
                let x = center + (value - position) * scale.spacing
                let isUnit = tick % parts == 0
                let isLabelled = isUnit && (tick / parts) % scale.labelStep == 0
                let fade = max(0, 1 - pow(abs(x - center) / center, 3))
                let height: CGFloat = isLabelled ? 16 : (isUnit ? 10 : 7)
                let color = value <= position + 0.001 ? tint : Theme.tertiary
                context.fill(Path(roundedRect: CGRect(x: x - 0.75, y: 0, width: 1.5, height: height), cornerRadius: 0.75),
                             with: .color(color.opacity(fade * (isLabelled ? 1 : 0.6))))
                if isLabelled {
                    let label = Text(scale.label(at: tick / parts)).font(.islandCaption).foregroundStyle(Theme.secondary.opacity(fade))
                    context.draw(label, at: CGPoint(x: x, y: size.height - 7))
                }
            }
        }
        .overlay(alignment: .top) {
            Capsule().fill(Theme.orange).frame(width: 3, height: 24)
        }
        .frame(height: 40)
    }
}

/// Tape you drag to set the timer.
struct TapeDial: View {
    let model: TimerModel
    @State private var drag: Drag?
    @State private var usesPointer = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Drag {
        var start: Int
        var position: Double
    }

    private var scale: TapeScale { TapeScale(unit: model.unit) }
    private var duration: Int { model.countdown.duration }

    var body: some View {
        Tape(position: drag?.position ?? scale.position(of: Double(duration)), scale: scale)
            .animation(drag != nil || reduceMotion ? nil : Theme.content, value: duration)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged(follow).onEnded { _ in settle() })
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onChange(of: isFocused) { if !isFocused { usesPointer = false } }
            .overlay {
                if isFocused, !usesPointer {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Theme.secondary, lineWidth: 1.5).padding(-3)
                }
            }
            .onKeyPress(keys: [.leftArrow, .downArrow], phases: [.down, .repeat]) { _ in step(-1) }
            .onKeyPress(keys: [.rightArrow, .upArrow], phases: [.down, .repeat]) { _ in step(1) }
            .accessibilityElement()
            .accessibilityLabel("Timer length, \(model.unit.name.lowercased())")
            .accessibilityValue(TimerFormat.spoken(duration))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
    }

    private func follow(_ gesture: DragGesture.Value) {
        usesPointer = true
        isFocused = true
        let start = drag?.start ?? duration
        let position = scale.position(from: start, draggedBy: gesture.translation.width)
        drag = Drag(start: start, position: position)
        let next = scale.snapped(position, keeping: start)
        guard next != duration else { return }
        model.setDuration(next)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func settle() {
        withAnimation(reduceMotion ? nil : Theme.content) { drag = nil }
    }

    @discardableResult
    private func step(_ steps: Int) -> KeyPress.Result {
        usesPointer = false
        model.setDuration(scale.stepped(duration, by: steps))
        return .handled
    }
}
