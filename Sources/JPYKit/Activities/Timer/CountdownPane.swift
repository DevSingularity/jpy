import SwiftUI

struct CountdownPane: View {
    let model: TimerModel
    let size: ActivitySize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var countdown: Countdown { model.shown }
    private var secondsLeft: Int { countdown.secondsLeft(at: model.now) }

    var body: some View {
        TimerLayout(model: model, size: size) {
            hero
        } middle: {
            if countdown.phase != .idle {
                if model.beside.isEmpty { timeLeftTape } else { OtherTimers(model: model, size: size) }
            } else if model.setsRound {
                TapeDial(seconds: model.focusLength, scale: TapeScale(unit: .minute, limits: FocusSession.limits),
                         label: model.setsBreak ? "Break length" : "Focus length", set: model.setFocusLength, start: model.startFocus)
            } else {
                TapeDial(seconds: countdown.duration, scale: TapeScale(unit: model.unit),
                         label: "Timer length, \(model.unit.name.lowercased())", set: model.setDuration, start: model.startTimer)
            }
        } controls: {
            if countdown.phase == .idle {
                TimerSetupControls(model: model, size: size)
            } else if model.isNaming {
                TimerNameField(question: "Name of this timer", text: Bindable(model).label, submit: model.saveName) { model.isNaming = false }.padding(.trailing, 4)
                MainButton(title: "Save", symbol: "checkmark", size: size, action: model.saveName)
            } else {
                controls
            }
        }
    }

    @ViewBuilder
    private var hero: some View {
        switch countdown.phase {
        case .idle: if model.setsRound { FocusHero(model: model) } else { DurationHero(model: model) }
        case .running, .paused:
            HStack(spacing: 12) {
                clock.fixedSize()
                if let words = countdown.name ?? (model.place == .main ? model.keeper.failure?.line : nil) {
                    beside(words)
                } else if countdown.session == nil, !model.beside.isEmpty {
                    IconButton(symbol: "pencil", label: "Name this timer", action: model.startNaming)
                }
            }
        case .finished: finished
        }
    }

    private var clock: some View {
        Text(TimerFormat.clock(secondsLeft))
            .font(.islandHero)
            .opticalMargin(TimerFormat.clock(secondsLeft))
            .foregroundStyle(countdown.isRunning ? Theme.primary : Theme.secondary)
            .contentTransition(.numericText(countsDown: true))
            // Only for what somebody changes. Rolled every second, the digits take more power than the rest of jpy together.
            .animation(reduceMotion ? nil : Theme.content, value: countdown.phase)
            .accessibilityLabel("Time left")
            .accessibilityValue(TimerFormat.spoken(secondsLeft))
    }

    /// Hours on half a page leave no room for a name.
    private func beside(_ words: String) -> some View {
        ViewThatFits(in: .horizontal) {
            Text(words).font(.islandTitle).foregroundStyle(Theme.secondary).lineLimit(2).help(model.keeper.failure?.reason ?? words)
                .frame(minWidth: 72, idealWidth: 72, maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: 0, height: 0)
        }
        .padding(.trailing, 8)
    }

    /// One big word, or a smaller one above the name and what the calendar said.
    @ViewBuilder
    private var finished: some View {
        let name = model.endedName ?? (countdown.session?.isFocus == false ? RoundName.clean(model.name).map { "Next: \($0)" } : nil), failure = model.place == .main ? model.keeper.failure : nil
        if name == nil, failure == nil {
            Text(finishedTitle).font(.islandHero).minimumScaleFactor(0.8).lineLimit(1)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(finishedTitle).font(.islandValue)
                HStack(spacing: 8) {
                    if let name { Text(name).help(name) }
                    if let failure { Text(failure.line).fixedSize().help(failure.reason) }
                }
                .font(.islandBody).foregroundStyle(Theme.secondary)
            }
            .lineLimit(1)
            .padding(.trailing, 8)
            .accessibilityElement(children: .combine)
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
