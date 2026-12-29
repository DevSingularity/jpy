import SwiftUI

/// The moving text. The line being read sits near the top, as close to the camera as it can be.
struct ScriptReader: View {
    let model: PrompterModel
    let state: NotchState
    let width: CGFloat
    let fontSize: CGFloat
    @State private var usesPointer = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lineHeight: CGFloat { (fontSize * 1.3).rounded() }
    /// Leaves room for most of one line above.
    private var focusY: CGFloat { lineHeight * 1.15 }

    var body: some View {
        script
            .overlay {
                ScriptPointer(onMove: { model.move(by: -$0 / lineHeight) }, onClick: click)
            }
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .overlay { focusRing }
            .onChange(of: isFocused) { if !isFocused { usesPointer = false } }
            .onKeyPress(keys: [.space, .upArrow, .downArrow, .leftArrow, .rightArrow], phases: [.down, .repeat], action: press)
            .onChange(of: [width, fontSize], initial: true) { model.use(width: width, fontSize: fontSize) }
            .accessibilityElement()
            .accessibilityLabel("Script")
            .accessibilityValue(currentLine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.toggle(holding: state) }
            .accessibilityAdjustableAction { model.move(by: $0 == .increment ? 1 : -1) }
    }

    private var script: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.1 : nil, paused: model.phase != .playing)) { context in
            lines(at: shown(model.position(at: model.phase == .playing ? context.date : Date())))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .mask { LinearGradient(stops: Self.fade, startPoint: .top, endPoint: .bottom) }
        .opacity(isCounting ? 0.5 : 1)
        .overlay(alignment: .top) { count }
    }

    private static let fade: [Gradient.Stop] = [
        .init(color: .clear, location: 0), .init(color: .black, location: 0.14), .init(color: .black, location: 0.8), .init(color: .clear, location: 1),
    ]

    @ViewBuilder
    private var focusRing: some View {
        if isFocused, !usesPointer {
            RoundedRectangle(cornerRadius: Theme.tileRadius - 4, style: .continuous).strokeBorder(Theme.secondary, lineWidth: 1.5).padding(4)
        }
    }

    private func click() {
        usesPointer = true
        isFocused = true
        model.toggle(holding: state)
    }

    private func press(_ key: KeyPress) -> KeyPress.Result {
        switch key.key {
        case .upArrow: model.move(by: -1)
        case .downArrow: model.move(by: 1)
        case .leftArrow: model.changeSpeed(by: -PrompterModel.speedStep)
        case .rightArrow: model.changeSpeed(by: PrompterModel.speedStep)
        default: if key.phase == .down { model.toggle(holding: state) }
        }
        return .handled
    }

    private var isCounting: Bool { if case .counting = model.phase { true } else { false } }

    private var currentLine: String {
        let lines = model.layout.lines
        let index = model.layout.index(at: model.playback.position)
        return lines.indices.contains(index) ? lines[index].text : ""
    }

    /// Whole lines at a time when motion is reduced.
    private func shown(_ position: Double) -> Double {
        let lines = model.layout.lines
        guard reduceMotion, !lines.isEmpty else { return position }
        return lines[model.layout.index(at: position)].top + 0.5
    }

    private func lines(at position: Double) -> some View {
        let lines = model.layout.lines
        let current = model.layout.index(at: position)
        let visible = max(0, current - 2)..<min(lines.count, current + 6)
        return ZStack(alignment: .top) {
            Color.clear
            ForEach(visible, id: \.self) { index in
                let distance = lines[index].top + 0.5 - position
                Text(lines[index].text)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .fixedSize()
                    .frame(height: lineHeight)
                    .opacity(Self.brightness(distance))
                    .offset(y: focusY - lineHeight / 2 + distance * lineHeight)
            }
        }
    }

    /// Full on the line being read, then falling away on both sides.
    static func brightness(_ distance: Double) -> Double {
        let away = max(0, abs(distance) - 0.5)
        return away < 0.5 ? 1 - away * 1.1 : max(0.12, 0.45 - (away - 0.5) * 0.2)
    }

    @ViewBuilder
    private var count: some View {
        if case .counting(let left) = model.phase {
            Text("\(left)")
                .font(.islandValue)
                .contentTransition(.numericText(countsDown: true))
                .animation(reduceMotion ? nil : Theme.content, value: left)
                // Sits in the gap above the first line.
                .frame(height: focusY)
                .accessibilityLabel("Starting in \(left)")
        }
    }
}

/// Vertical scroll and drag move the script, a click plays or pauses it.
private struct ScriptPointer: NSViewRepresentable {
    /// Points the text should follow, down is positive.
    let onMove: (CGFloat) -> Void
    let onClick: () -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }

    func updateNSView(_ view: Catcher, context: Context) {
        view.onMove = onMove
        view.onClick = onClick
    }

    final class Catcher: NSView {
        var onMove: (CGFloat) -> Void = { _ in }
        var onClick: () -> Void = {}
        private var travelled: CGFloat = 0

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func isAccessibilityElement() -> Bool { false }

        override func scrollWheel(with event: NSEvent) {
            guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return }
            onMove(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12))
        }

        override func mouseDown(with event: NSEvent) { travelled = 0 }

        override func mouseDragged(with event: NSEvent) {
            travelled += abs(event.deltaY) + abs(event.deltaX)
            onMove(event.deltaY)
        }

        override func mouseUp(with event: NSEvent) {
            if travelled < 3 { onClick() }
        }
    }
}
