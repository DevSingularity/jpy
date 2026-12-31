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

    /// Made of shapes, because a Canvas keeps 47 MB for the graphics processor while it is on screen.
    var body: some View {
        GeometryReader { room in
            let center = room.size.width / 2, start = max(-Self.band, center - position * scale.spacing)
            let ticks = ticks(within: center)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4).fill(Theme.lit(tint)).opacity(0.24).frame(width: center - start, height: Self.band).offset(x: start)
                ZStack(alignment: .topLeading) {
                    drawn(ticks.filter { $0.value <= position + 0.001 }, from: center, tint)
                    drawn(ticks.filter { $0.value > position + 0.001 }, from: center, Theme.tertiary)
                    ForEach(ticks.filter(\.isLabelled)) { tick in
                        Text(scale.label(at: Int(tick.value))).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
                            .position(x: x(of: tick, from: center), y: room.size.height - 6)
                    }
                }
                .mask(Self.fade)
            }
        }
        // Runs off both sides of the tile, which clips it.
        .padding(.horizontal, -Theme.margin)
        .overlay(alignment: .top) {
            Capsule().fill(Theme.lit(Theme.orange)).frame(width: 3, height: Self.band + 4).offset(y: -2)
        }
        .frame(height: 40)
    }

    private struct Tick: Identifiable {
        let id: Int
        let value: Double
        let height: CGFloat
        let isLabelled: Bool
    }

    private static let fade: LinearGradient = {
        let stops = stride(from: 0, through: 1, by: 0.0625).map { place in
            Gradient.Stop(color: .black.opacity(1 - pow(abs(place * 2 - 1), 3)), location: place)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }()

    private func x(of tick: Tick, from center: CGFloat) -> CGFloat { center + (tick.value - position) * scale.spacing }

    private func ticks(within reach: CGFloat) -> [Tick] {
        let reach = reach / scale.spacing + 1, parts = scale.subdivisions
        let longest = Int(scale.position(of: Double(scale.limits.upperBound)).rounded(.up))
        let first = max(0, Int((position - reach) * Double(parts))), last = min(longest * parts, Int((position + reach) * Double(parts)))
        guard first <= last else { return [] }
        return (first...last).map { tick in
            let isUnit = tick % parts == 0, isLabelled = isUnit && (tick / parts) % scale.labelStep == 0
            return Tick(id: tick, value: Double(tick) / Double(parts), height: isLabelled ? 14 : (isUnit ? 9 : 6), isLabelled: isLabelled)
        }
    }

    private func drawn(_ ticks: [Tick], from center: CGFloat, _ color: Color) -> some View {
        ForEach([true, false], id: \.self) { isLabelled in
            Path { path in
                for tick in ticks where tick.isLabelled == isLabelled {
                    path.addRoundedRect(in: CGRect(x: x(of: tick, from: center) - 0.75, y: 0, width: 1.5, height: tick.height), cornerSize: CGSize(width: 0.75, height: 0.75))
                }
            }
            .fill(color.opacity(isLabelled ? 1 : 0.6))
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
