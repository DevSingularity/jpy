import SwiftUI

struct PrompterView: View {
    let model: PrompterModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        if let failure = model.archive.loadFailure {
            Tile {
                Notice(symbol: "exclamationmark.triangle", title: "Could not read your scripts", message: "\(failure) The file is left as it was.",
                       actionTitle: "Try again", action: model.archive.load, isFault: true)
            }
        } else {
            switch model.pane {
            case .editing: Tile { ScriptEditor(model: model, state: state, isFull: size == .full) }
            case .pace: Tile { PacePane(model: model) }
            case .rewriting: Tile { RewritePane(model: model, isFull: size == .full) }
            case .reading: reading
            }
        }
    }

    @ViewBuilder
    private var reading: some View {
        if let failure = model.importFailure {
            Tile {
                Notice(symbol: "doc.questionmark", title: "Nothing was added", message: failure, actionTitle: "OK", action: model.dismissImportFailure)
            }
        } else if !model.hasText {
            Tile { EmptyScript(model: model, state: state) }
        } else if let problem = model.voiceProblem {
            Tile { VoiceNotice(model: model, state: state, problem: problem) }
        } else {
            Tile(padding: 0) { PrompterStage(model: model, state: state, isFull: size == .full) }
        }
    }
}

private struct EmptyScript: View {
    let model: PrompterModel
    let state: NotchState

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: ActivityID.prompter.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.secondary)
            Text("Read it, eyes on the camera").font(.islandTitle)
            Text("Your script scrolls right under the lens.").font(.islandCaption).foregroundStyle(Theme.secondary)
            HStack(spacing: 6) {
                if model.archive.library.scripts.count > 1 || model.removed != nil { ScriptMenu(model: model, state: state) }
                Button("Write") { model.isEditing = true }.buttonStyle(IslandButtonStyle())
                Button("Import") { ScriptPicker.open(model: model, state: state) }.buttonStyle(IslandButtonStyle())
                Button("Paste script") { model.paste(Clipboard.general.string(forType: .string)) }
                    .buttonStyle(IslandButtonStyle(kind: .filled))
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Says why voice does not work, and never leaves the reader stuck.
private struct VoiceNotice: View {
    let model: PrompterModel
    let state: NotchState
    let problem: VoiceProblem
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "mic.slash.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.secondary)
            Text(problem.title).font(.islandTitle).lineLimit(1)
            Text(problem.message).font(.islandCaption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            // Side by side they do not fit into half a page.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { buttons.fixedSize() }
                VStack(spacing: 6) { buttons.fixedSize() }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var buttons: some View {
        if let url = problem.settingsURL {
            Button("Open System Settings") { openURL(url); model.dismissVoiceProblem() }.buttonStyle(IslandButtonStyle())
        } else {
            Button("Try again") { model.dismissVoiceProblem(); model.toggle(holding: state) }.buttonStyle(IslandButtonStyle())
        }
        Button(problem.instead == .steady ? "Scroll steadily" : problem.instead.title) { model.scroll(problem.instead, holding: state) }.buttonStyle(IslandButtonStyle(kind: .filled))
    }
}

private struct PrompterStage: View {
    let model: PrompterModel
    let state: NotchState
    let isFull: Bool

    var body: some View {
        let options = model.options
        ZStack(alignment: .bottom) {
            ScriptReader(model: model, state: state, width: options.columnWidth.points(isFull: isFull),
                         fontSize: options.textSize.points(isFull: isFull), spacing: options.lineSpacing.factor)
                .overlay(alignment: .top) {
                    if let take = model.finished { TakeNotice(model: model, take: take).frame(height: ReadingPlace.height) }
                }
            PrompterControls(model: model, state: state, isFull: isFull)
                .frame(height: 32)
                .padding(.horizontal, isFull ? Theme.margin : 10)
                .padding(.bottom, 10)
        }
        .onHover { model.point($0) }
    }
}

/// How it went, in the place of the text that is over.
private struct TakeNotice: View {
    let model: PrompterModel
    let take: Take

    private var seconds: Int { Int(take.seconds.rounded()) }
    private var speed: Int { Int((take.speed(upTo: model.layout.words) / 5).rounded()) * 5 }
    private var detail: String {
        [Take.compared(seconds, to: model.script.length), model.options.followsVoice && speed > 0 ? "About \(speed) words a minute" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
    /// The speed is only used to say how long a script takes, so it is worth getting right.
    private var isNewSpeed: Bool {
        model.options.followsVoice && model.script.length == nil && Pace.speeds.contains(Double(speed)) && abs(Double(speed) - model.speed) >= 5
    }

    var body: some View {
        VStack(spacing: 4) {
            Text("Read in \(TimerFormat.clock(seconds))").font(.islandValue)
            if !detail.isEmpty { Text(detail).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1) }
            HStack(spacing: 6) {
                if !take.skipped.isEmpty {
                    Button(take.skipped.count == 1 ? "Show what you skipped" : "Show \(take.skipped.count) skipped parts", action: model.showSkipped)
                        .buttonStyle(IslandButtonStyle())
                }
                if isNewSpeed {
                    Button("Use \(speed) wpm") { model.setSpeed(Double(speed)) }.buttonStyle(IslandButtonStyle())
                        .help("Reading times will use your own speed")
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }
}

extension PrompterModel {
    func breakLines(isFull: Bool) {
        use(width: options.columnWidth.points(isFull: isFull), fontSize: options.textSize.points(isFull: isFull))
    }
}

extension PrompterOptions.TextSize {
    func points(isFull: Bool) -> CGFloat {
        switch self {
        case .small: isFull ? 22 : 17
        case .medium: isFull ? 28 : 20
        case .large: isFull ? 34 : 24
        }
    }
}

extension PrompterOptions.ColumnWidth {
    /// Short lines keep the eyes from travelling away from the camera.
    func points(isFull: Bool) -> CGFloat {
        switch self {
        case .narrow: isFull ? 360 : 200
        case .medium: isFull ? 480 : 250
        case .wide: (isFull ? Theme.fullWidth : Theme.halfWidth) - Theme.margin * 2
        }
    }
}

extension PrompterOptions.LineSpacing {
    var factor: CGFloat {
        switch self {
        case .tight: 1.15
        case .normal: 1.3
        case .open: 1.5
        }
    }
}
