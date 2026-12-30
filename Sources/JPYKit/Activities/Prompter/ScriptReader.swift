import SwiftUI

/// Where the line being read sits. Pure geometry, in points from the top of the text.
struct ReadingPlace {
    /// What stays free above the controls.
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
            .onKeyPress(keys: [.space, .upArrow, .downArrow, .leftArrow, .rightArrow, .pageUp, .pageDown, .home], phases: [.down, .repeat], action: press)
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
        .mask { LinearGradient(stops: Self.fade(aboveControls: model.showsControls), startPoint: .top, endPoint: .bottom).animation(Theme.content, value: model.showsControls) }
        .opacity(model.finished != nil ? 0 : isCounting ? 0.5 : 1)
    }

    /// The lines ahead use the room of the controls while those are away, and stop short of the time.
    private static func fade(aboveControls: Bool) -> [Gradient.Stop] {
        let end = aboveControls ? ReadingPlace.height : Theme.contentHeight - 22, height = Theme.contentHeight
        return [.init(color: .clear, location: 0), .init(color: .black, location: 16 / height), .init(color: .black, location: (end - 23) / height),
                .init(color: .clear, location: end / height)]
    }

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
        case .pageUp: if key.phase == .down { model.back() }
        case .pageDown: if key.phase == .down { model.next(holding: state) }
        case .home: model.go(to: 0)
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
        let marks = model.phase == .paused ? model.take.flatMap { $0.skipped.isEmpty ? nil : $0 } : nil
        // One thing stands out at a time.
        let word = model.options.highlight == .word && marks == nil ? model.currentWord(at: position) : nil
        let scroll = max(position, place.firstScroll)
        let visible = max(0, current - 2)..<min(lines.count, current + 6)
        return ZStack(alignment: .top) {
            Color.clear
            ForEach(visible, id: \.self) { index in
                let distance = lines[index].top + 0.5 - position
                Text(Self.styled(lines[index], word: index == current ? word : nil, skipped: marks))
                    .font(.system(size: lines[index].isHeading ? fontSize * 0.6 : fontSize, weight: .semibold, design: .rounded))
                    // `ScriptLayout` measured the lines in these letters.
                    .fontDesign(.rounded)
                    .lineLimit(1)
                    .fixedSize(horizontal: !lines[index].isHeading, vertical: true)
                    .frame(maxWidth: lines[index].isHeading ? width : nil)
                    .frame(height: lineHeight)
                    .opacity(Self.brightness(distance))
                    .offset(y: place.focusY + (lines[index].top - scroll) * lineHeight)
            }
        }
    }

    /// Cues are quieter than words. With a word to point out, the rest of its line steps back.
    static func styled(_ line: ScriptLayout.Line, word: Int?, skipped take: Take? = nil) -> AttributedString {
        var next = line.firstWord
        return line.pieces.reduce(into: AttributedString()) { result, piece in
            var text = AttributedString(piece.text)
            text.foregroundColor = Theme.primary
            switch piece.kind {
            case .cue: text.foregroundColor = Theme.tertiary
            case .heading: text.foregroundColor = Theme.secondary
            case .plain: break
            case .word:
                if let word, next != word { text.foregroundColor = Theme.primary.opacity(next < word ? 0.42 : 0.78) }
                if take?.isSkipped(next) == true {
                    text.foregroundColor = Theme.orange
                    text.underlineStyle = .single
                }
                next += 1
            }
            result += text
        }
    }

    /// Full on the line being read. What comes next stays easier to see than what is over.
    static func brightness(_ distance: Double) -> Double {
        let away = max(0, abs(distance) - 0.5)
        let rest = distance > 0 ? 0.62 : 0.34
        return away < 0.5 ? 1 - away * 2 * (1 - rest) : max(0.12, rest - (away - 0.5) * 0.2)
    }
}
