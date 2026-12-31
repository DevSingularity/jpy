import SwiftUI

/// Only the time stays while the script moves and the pointer is away.
struct PrompterControls: View {
    let model: PrompterModel
    let state: NotchState
    let isFull: Bool

    private var showsAll: Bool { model.showsControls }
    private var isMoving: Bool { model.phase != .paused && model.phase != .peeking }
    private var followsVoice: Bool { model.options.followsVoice }
    private var usesMicrophone: Bool { model.options.scrolling != .steady }

    var body: some View {
        HStack(spacing: isFull ? 4 : 0) {
            HStack(spacing: isFull ? 4 : 0) {
                ScriptMenu(model: model, state: state)
                IconButton(symbol: "pencil", label: "Edit script") { model.isEditing = true }
                IconButton(symbol: "arrow.counterclockwise", label: model.layout.parts.count > 1 ? "Read this part again" : "Back to the start", action: model.retake)
                if isFull {
                    IconButton(symbol: "textformat.size", label: "Text size", action: model.cycleTextSize)
                        .accessibilityValue(model.options.textSize.rawValue)
                }
            }
            .modifier(Shown(isShown: showsAll))
            .frame(maxWidth: .infinity, alignment: .leading)
            play
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    MenuButton(symbol: usesMicrophone ? "mic.fill" : "mic", label: "Scrolling", state: state, isSelected: usesMicrophone, items: scrolling)
                        .accessibilityValue(model.options.scrolling.title)
                    // The voice sets the pace, and a half tile has no room to spare.
                    if isFull || !followsVoice { pace }
                }
                .modifier(Shown(isShown: showsAll))
                status
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .animation(Theme.content, value: showsAll)
    }

    private func scrolling() -> [NSMenuItem] {
        [.sectionHeader(title: "Scrolling")] + PrompterOptions.Scrolling.allCases.map { scrolling in
            let item = ActionMenuItem(title: scrolling.title) { model.setScrolling(scrolling) }
            item.state = model.options.scrolling == scrolling ? .on : .off
            return item
        }
    }

    /// The count takes the place of the button, where it covers no text.
    @ViewBuilder
    private var play: some View {
        if case .counting(let left) = model.phase, !showsAll {
            Text("\(left)")
                .font(.islandValue)
                .contentTransition(.numericText(countsDown: true))
                .animation(Theme.content, value: left)
                .frame(width: 32)
                .accessibilityLabel("Starting in \(left)")
        } else {
            Button { model.toggle(holding: state) } label: {
                Image(systemName: isMoving ? "pause.fill" : "play.fill").frame(width: 8)
            }
            .buttonStyle(IslandButtonStyle(kind: .filled))
            .help(playLabel)
            .accessibilityLabel(playLabel)
            .disabled(!model.hasScript)
            .modifier(Shown(isShown: showsAll))
        }
    }

    @ViewBuilder
    private var pace: some View {
        let steps = isFull && !followsVoice && model.script.length == nil
        if steps {
            IconButton(symbol: "minus", label: "Slower") { model.changeSpeed(by: -Pace.step) }
                .disabled(model.speed <= Pace.speeds.lowerBound)
        }
        Button { model.pane = .pace } label: {
            HStack(spacing: 3) {
                if model.isTooFast { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)) }
                Text(model.isTooFast ? "\(Int(model.speed.rounded()))" : "\(Int(model.speed.rounded())) wpm")
            }
            .font(.islandBody)
            .foregroundStyle(model.isTooFast ? Theme.orange : Theme.primary)
            .contentTransition(.numericText())
            .lineLimit(1)
            .frame(width: isFull ? 66 : 56, height: 26)
        }
        .buttonStyle(ChipStyle(fill: .clear, radius: 13))
        .help(model.isTooFast ? "Too fast to say. Change the speed or length" : "Change the speed or length")
        .accessibilityLabel("Speed and length")
        .accessibilityValue("\(Int(model.speed.rounded())) words a minute\(model.isTooFast ? ", too fast to say" : "")")
        if steps {
            IconButton(symbol: "plus", label: "Faster") { model.changeSpeed(by: Pace.step) }
                .disabled(model.speed >= Pace.speeds.upperBound)
        }
    }

    private var playLabel: String {
        switch model.phase {
        case .paused: model.isAtEnd ? "Play again" : "Play"
        case .preparing: "Cancel"
        case .counting: "Skip the count"
        case .playing: "Pause"
        case .peeking: "Resume"
        }
    }

    @ViewBuilder
    private var status: some View {
        if model.phase == .preparing {
            Text(isFull ? "Getting ready" : "Ready…").font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1).fixedSize()
                .frame(width: isFull ? 84 : 40, alignment: .trailing)
        } else {
            TimelineView(.animation(minimumInterval: 0.5, paused: !model.isMoving)) { context in
                let seconds = Int(model.timeLeft(at: model.phase == .playing ? context.date : Date()).rounded(.up))
                // Minutes only on a half tile, so an hour still fits.
                Text(isFull ? "\(TimerFormat.clock(seconds)) left" : String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .font(.islandBody)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .frame(width: isFull ? 84 : 40, alignment: .trailing)
                    .overlay(alignment: .leading) { if model.isListening { live } }
                    .accessibilityLabel("Time left")
                    .accessibilityValue(TimerFormat.spoken(seconds))
            }
        }
    }
}

private extension PrompterControls {
    /// Quieter while the text waits for a voice.
    var live: some View {
        let waits = model.isTalking == false
        return Image(systemName: "mic.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(waits ? Theme.tertiary : Theme.primary)
            .animation(Theme.content, value: waits)
            .offset(x: isFull ? -2 : -16)
            .accessibilityLabel(waits ? "Microphone on, waiting for your voice" : "Microphone on")
    }
}

/// Hidden controls take no clicks and no focus, so a press on the moving text always pauses it.
private struct Shown: ViewModifier {
    let isShown: Bool
    func body(content: Content) -> some View { content.opacity(isShown ? 1 : 0).allowsHitTesting(isShown).disabled(!isShown) }
}
