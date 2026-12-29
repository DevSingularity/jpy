import SwiftUI

struct PrompterView: View {
    let model: PrompterModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        if let failure = model.loadFailure {
            Tile {
                Notice(symbol: "exclamationmark.triangle", title: "Could not read your script", message: "\(failure) It is left as it was.",
                       actionTitle: "Try again", action: model.load)
            }
        } else if model.isEditing {
            Tile { ScriptEditor(model: model, isFull: size == .full) }
        } else if !model.hasText {
            Tile { EmptyScript(model: model) }
        } else {
            Tile(padding: 0) { PrompterStage(model: model, state: state, isFull: size == .full) }
        }
    }
}

private struct EmptyScript: View {
    let model: PrompterModel

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: ActivityID.prompter.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.secondary)
            Text("Read it, eyes on the camera").font(.islandTitle)
            Text("Your script scrolls right under the lens.").font(.islandCaption).foregroundStyle(Theme.secondary)
            HStack(spacing: 6) {
                Button("Write") { model.isEditing = true }.buttonStyle(IslandButtonStyle())
                Button("Paste script") { model.replace(with: NSPasteboard.general.string(forType: .string)) }
                    .buttonStyle(IslandButtonStyle(kind: .filled))
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PrompterStage: View {
    let model: PrompterModel
    let state: NotchState
    let isFull: Bool
    @State private var isHovering = false

    private var fontSize: CGFloat {
        switch model.textSize {
        case .small: isFull ? 22 : 17
        case .medium: isFull ? 28 : 20
        case .large: isFull ? 34 : 24
        }
    }
    /// Narrow on purpose. Short lines keep the eyes from travelling away from the camera.
    private var width: CGFloat { isFull ? 480 : Theme.halfWidth - Theme.margin * 2 }

    var body: some View {
        VStack(spacing: 0) {
            ScriptReader(model: model, state: state, width: width, fontSize: fontSize)
            PrompterControls(model: model, state: state, isFull: isFull, showsAll: model.phase == .paused || isHovering)
                .frame(height: 32)
                .padding(.horizontal, isFull ? Theme.margin : 10)
                .padding(.bottom, 10)
        }
        .onHover { isHovering = $0 }
    }
}

/// Only the time stays while the script moves and the pointer is away.
private struct PrompterControls: View {
    let model: PrompterModel
    let state: NotchState
    let isFull: Bool
    let showsAll: Bool

    private var isMoving: Bool { model.phase != .paused }

    var body: some View {
        HStack(spacing: isFull ? 4 : 0) {
            HStack(spacing: isFull ? 4 : 0) {
                IconButton(symbol: "pencil", label: "Edit script") { model.isEditing = true }
                IconButton(symbol: "arrow.counterclockwise", label: "Back to the start", action: model.restart)
                IconButton(symbol: "textformat.size", label: "Text size", action: model.cycleTextSize)
                    .accessibilityValue(model.textSize.rawValue)
            }
            .opacity(showsAll ? 1 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.toggle(holding: state) } label: {
                Image(systemName: isMoving ? "pause.fill" : "play.fill").frame(width: 8)
            }
            .buttonStyle(IslandButtonStyle(kind: .filled))
            .help(playLabel)
            .accessibilityLabel(playLabel)
            .disabled(!model.hasScript)
            .opacity(showsAll ? 1 : 0)
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    IconButton(symbol: "minus", label: "Slower") { model.changeSpeed(by: -PrompterModel.speedStep) }
                        .disabled(model.speed <= PrompterModel.speeds.lowerBound)
                    Text(isFull ? "\(Int(model.speed)) wpm" : "\(Int(model.speed))")
                        .font(.islandBody)
                        .contentTransition(.numericText())
                        .frame(width: isFull ? 58 : 24)
                        .accessibilityLabel("\(Int(model.speed)) words per minute")
                    IconButton(symbol: "plus", label: "Faster") { model.changeSpeed(by: PrompterModel.speedStep) }
                        .disabled(model.speed >= PrompterModel.speeds.upperBound)
                }
                .opacity(showsAll ? 1 : 0)
                timeLeft
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .animation(Theme.content, value: showsAll)
    }

    private var playLabel: String {
        switch model.phase {
        case .paused: model.isAtEnd ? "Play again" : "Play"
        case .counting: "Skip the count"
        case .playing: "Pause"
        }
    }

    private var timeLeft: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: model.phase != .playing)) { context in
            let seconds = Int(model.timeLeft(at: model.phase == .playing ? context.date : Date()).rounded(.up))
            Text(isFull ? "\(TimerFormat.clock(seconds)) left" : TimerFormat.clock(seconds))
                .font(.islandBody)
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .frame(width: isFull ? 72 : 34, alignment: .trailing)
                .accessibilityLabel("Time left")
                .accessibilityValue(TimerFormat.spoken(seconds))
        }
    }
}
