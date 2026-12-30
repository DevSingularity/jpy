import SwiftUI

struct CountdownPane: View {
    let model: TimerModel
    let size: ActivitySize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var countdown: Countdown { model.countdown }
    private var secondsLeft: Int { countdown.secondsLeft(at: model.now) }

    var body: some View {
        TimerLayout(model: model, size: size) {
            hero
        } middle: {
            if countdown.phase != .idle {
                timeLeftTape
            } else if model.isFocusing {
                TapeDial(seconds: model.focusLength, scale: TapeScale(unit: .minute, limits: FocusSession.limits),
                         label: model.setsBreak ? "Break length" : "Focus length", set: model.setFocusLength, start: model.startFocus)
            } else {
                TapeDial(seconds: countdown.duration, scale: TapeScale(unit: model.unit),
                         label: "Timer length, \(model.unit.name.lowercased())", set: model.setDuration, start: model.startTimer)
            }
        } controls: {
            if countdown.phase == .idle { TimerSetupControls(model: model, size: size) } else { controls }
        }
    }

    @ViewBuilder
    private var hero: some View {
        switch countdown.phase {
        case .idle: if model.isFocusing { FocusHero(model: model) } else { DurationHero(model: model) }
        case .running, .paused:
            Text(TimerFormat.clock(secondsLeft))
                .font(.islandHero)
                .opticalMargin(TimerFormat.clock(secondsLeft))
                .foregroundStyle(countdown.isRunning ? Theme.primary : Theme.secondary)
                .contentTransition(.numericText(countsDown: true))
                // Only for what somebody changes. Rolled every second, the digits take more power than the rest of jpy together.
                .animation(reduceMotion ? nil : Theme.content, value: countdown.phase)
                .accessibilityLabel("Time left")
                .accessibilityValue(TimerFormat.spoken(secondsLeft))
        case .finished: Text(finishedTitle).font(.islandHero).minimumScaleFactor(0.8).lineLimit(1)
        }
    }

    private var finishedTitle: String {
        switch countdown.session {
        case .focus: "Well done"
        case .rest: "Break over"
        case nil: "Time's up"
        }
    }

    /// Zooms to seconds for the last minute.
    private var timeLeftTape: some View {
        let scale = TapeScale(unit: secondsLeft > 60 ? .minute : .second)
        return Tape(position: scale.stop(near: scale.position(of: Double(secondsLeft))), scale: scale, tint: countdown.isRunning ? Theme.orange : Theme.secondary)
            .animation(reduceMotion ? nil : Theme.content, value: scale.unit == .second ? secondsLeft : 0)
            .animation(reduceMotion ? nil : Theme.content, value: countdown.phase)
            .id(scale.unit)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var controls: some View {
        switch countdown.phase {
        case .idle: EmptyView()
        case .running(let end):
            caption("\(runningName) \(end.formatted(date: .omitted, time: .shortened))")
            Spacer(minLength: 0)
            secondary
            MainButton(title: "Pause", symbol: "pause.fill", size: size, action: model.pauseTimer)
        case .paused:
            caption(sessionName.map { "\($0) paused" } ?? "Paused")
            Spacer(minLength: 0)
            secondary
            MainButton(title: "Resume", symbol: "play.fill", size: size, action: model.resumeTimer)
        case .finished(let end):
            if countdown.session == nil || model.missedEnd != nil {
                caption((size == .full ? "Ended " : "") + model.label(end))
            } else {
                FocusTotal(model: model, detail: size == .full ? .rounds : .none)
            }
            Spacer(minLength: 0)
            if model.canExtend { extend }
            Button("Dismiss", action: model.cancelTimer).buttonStyle(IslandButtonStyle())
            next
        }
    }

    private var next: some View {
        let (title, action): (String, () -> Void) = switch countdown.session {
        case .focus: (model.isLongBreakNext ? "Long break" : "Start break", model.startBreak)
        case .rest: ("Focus", model.startFocus)
        case nil: ("Restart", model.restartTimer)
        }
        return Button(title, action: action).buttonStyle(IslandButtonStyle(kind: .filled, tint: Theme.orange))
    }

    private var runningName: String {
        guard let session = countdown.session else { return "Ends" }
        guard session.isFocus else { return "Break until" }
        return size == .full ? model.roundName.map { "\($0), until" } ?? "Focus until" : "Focus until"
    }

    private var sessionName: String? { countdown.session.map { $0.isFocus ? "Focus" : "Break" } }

    @ViewBuilder
    private var secondary: some View {
        IconButton(symbol: "xmark", label: "Cancel timer", action: model.cancelTimer)
        if countdown.session?.isFocus == false {
            IconButton(symbol: "forward.end.fill", label: "Skip break, start focus", action: model.startFocus)
        } else {
            IconButton(symbol: "arrow.counterclockwise", label: "Restart timer", action: model.restartTimer)
        }
        extend
    }

    private var extend: some View {
        Button(size == .full ? "+5 min" : "+5", action: model.extendTimer)
            .buttonStyle(IslandButtonStyle())
            .help("Add 5 minutes")
            .accessibilityLabel("Add 5 minutes")
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.92)
    }
}
