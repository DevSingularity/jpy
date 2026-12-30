import SwiftUI

/// Where the line being read sits. Pure geometry, in points from the top of the text.
struct ReadingPlace {
    static let height = Theme.contentHeight - 42
    static let top: CGFloat = 6
    let lineHeight: CGFloat

    /// The next line matters more than the last one, so the last one shows only when three whole lines fit.
    private var showsLast: Bool { lineHeight * 3 + 4 <= Self.height }
    var focusY: CGFloat { showsLast ? lineHeight * 1.5 + 4 : lineHeight * 0.5 + Self.top }
    /// The text starts at the top edge and stays there until the reader reaches the focus line.
    var firstScroll: CGFloat { (focusY - Self.top) / lineHeight }
}

/// The moving text. The line being read sits near the top, as close to the camera as it can be.
struct ScriptReader: View {
    let model: PrompterModel
    let state: NotchState
    let width: CGFloat
    let fontSize: CGFloat
    let spacing: CGFloat
    @State private var usesPointer = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lineHeight: CGFloat { (fontSize * spacing).rounded() }
    private var place: ReadingPlace { ReadingPlace(lineHeight: lineHeight) }

    var body: some View {
        script
            .overlay {
                ScriptPointer(onMove: { model.move(by: -$0 / lineHeight) }, onClick: click)
            }
            // The lines run past the tile. What VoiceOver outlines should not.
            .contentShape(.accessibility, .rect)
            .accessibilityElement()
            .accessibilityLabel("Script")
            .accessibilityHint("Plays or pauses. Adjust it to move by a line.")
            .accessibilityValue(currentLine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.toggle(holding: state) }
            .accessibilityAdjustableAction { model.move(by: $0 == .increment ? 1 : -1) }
            // After the lines above, or VoiceOver is not told that the focus is here.
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .overlay { focusRing }
            .onChange(of: isFocused) { if !isFocused { usesPointer = false } }
            .onKeyPress(keys: [.space, .upArrow, .downArrow, .leftArrow, .rightArrow], phases: [.down, .repeat], action: press)
            .onChange(of: [width, fontSize], initial: true) { model.use(width: width, fontSize: fontSize) }
            // The button that started it is about to hide, and Space has to stop it again.
            .onChange(of: model.showsControls) { if !model.showsControls, NSApp.currentEvent?.type == .keyDown { isFocused = true } }
    }

    private var script: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.1 : nil, paused: model.phase != .playing)) { context in
            lines(at: shown(model.position(at: model.phase == .playing ? context.date : Date())))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .scaleEffect(x: model.options.isMirrored ? -1 : 1)
        .mask { LinearGradient(stops: Self.fade, startPoint: .top, endPoint: .bottom) }
        .opacity(isCounting ? 0.5 : 1)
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
        case .leftArrow: model.changeSpeed(by: -Pace.step)
        case .rightArrow: model.changeSpeed(by: Pace.step)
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
        let word = model.options.highlight == .word ? model.currentWord(at: position) : nil
        let scroll = max(position, place.firstScroll)
        let visible = max(0, current - 2)..<min(lines.count, current + 6)
        return ZStack(alignment: .top) {
            Color.clear
            ForEach(visible, id: \.self) { index in
                let distance = lines[index].top + 0.5 - position
                Text(Self.styled(lines[index], word: index == current ? word : nil))
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    // `ScriptLayout` measured the lines in these letters.
                    .fontDesign(.rounded)
                    .fixedSize()
                    .frame(height: lineHeight)
                    .opacity(Self.brightness(distance))
                    .offset(y: place.focusY + (lines[index].top - scroll) * lineHeight)
            }
        }
    }

    /// Cues are quieter than words. With a word to point out, the rest of its line steps back.
    static func styled(_ line: ScriptLayout.Line, word: Int?) -> AttributedString {
        var next = line.firstWord
        return line.pieces.reduce(into: AttributedString()) { result, piece in
            var text = AttributedString(piece.text)
            text.foregroundColor = Theme.primary
            switch piece.kind {
            case .cue: text.foregroundColor = Theme.tertiary
            case .plain: break
            case .word:
                if let word, next != word { text.foregroundColor = Theme.primary.opacity(next < word ? 0.42 : 0.78) }
                next += 1
            }
            result += text
        }
    }

    /// Full on the line being read, then falling away on both sides.
    static func brightness(_ distance: Double) -> Double {
        let away = max(0, abs(distance) - 0.5)
        return away < 0.5 ? 1 - away * 1.1 : max(0.12, 0.45 - (away - 0.5) * 0.2)
    }
}
