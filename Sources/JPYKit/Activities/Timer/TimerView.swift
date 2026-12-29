import SwiftUI

struct TimerView: View {
    let model: TimerModel
    let size: ActivitySize

    var body: some View {
        Tile {
            switch model.mode {
            case .timer: CountdownPane(model: model, size: size)
            case .stopwatch: StopwatchPane(model: model, size: size)
            }
        }
    }
}

/// Hero and mode switch on top, tape in the middle, controls below.
private struct TimerLayout<Hero: View, Middle: View, Controls: View>: View {
    @Bindable var model: TimerModel
    let size: ActivitySize
    @ViewBuilder var hero: Hero
    @ViewBuilder var middle: Middle
    @ViewBuilder var controls: Controls

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                hero.frame(height: 40)
                Spacer(minLength: 0)
                if size == .full {
                    Segments(options: [(.timer, "Timer"), (.stopwatch, "Stopwatch")], selection: $model.mode)
                } else {
                    IconButton(symbol: "hourglass", label: "Timer", tint: tint(.timer), isSelected: model.mode == .timer) { model.mode = .timer }
                    IconButton(symbol: "stopwatch.fill", label: "Stopwatch", tint: tint(.stopwatch), isSelected: model.mode == .stopwatch) {
                        model.mode = .stopwatch
                    }
                }
            }
            Spacer(minLength: 0)
            middle
            Spacer(minLength: 0)
            HStack(spacing: 4) { controls }.frame(height: 32)
        }
    }

    private func tint(_ mode: TimerModel.Mode) -> Color { model.mode == mode ? Theme.primary : Theme.secondary }
}

private struct CountdownPane: View {
    let model: TimerModel
    let size: ActivitySize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var countdown: Countdown { model.countdown }

    var body: some View {
        TimerLayout(model: model, size: size) {
            switch countdown.phase {
            case .idle: DurationHero(model: model)
            case .running, .paused:
                Text(TimerFormat.clock(countdown.secondsLeft(at: model.now)))
                    .font(.islandHero)
                    .foregroundStyle(countdown.isRunning ? Theme.primary : Theme.secondary)
                    .accessibilityLabel("Time left")
                    .accessibilityValue(TimerFormat.spoken(countdown.secondsLeft(at: model.now)))
            case .finished: Text("Time's up").font(.islandHero).minimumScaleFactor(0.8).lineLimit(1)
            }
        } middle: {
            if countdown.phase == .idle { TapeDial(model: model) } else { timeLeftTape }
        } controls: {
            controls
        }
    }

    /// Zooms to seconds for the last minute.
    private var timeLeftTape: some View {
        let seconds = countdown.secondsLeft(at: model.now)
        let scale = TapeScale(unit: seconds > 60 ? .minute : .second)
        return Tape(position: scale.position(of: Double(seconds)), scale: scale, tint: countdown.isRunning ? Theme.orange : Theme.secondary)
            .animation(reduceMotion ? nil : Theme.content, value: seconds)
            .id(scale.unit)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var controls: some View {
        switch countdown.phase {
        case .idle:
            HStack(spacing: size == .full ? 6 : 3) {
                ForEach(TimerModel.presets, id: \.self) { minutes in
                    PresetButton(minutes: minutes, isSelected: countdown.duration == minutes * 60, isWide: size == .full) {
                        model.setDuration(minutes * 60)
                    }
                }
            }
            Spacer(minLength: 0)
            MainButton(title: "Start", symbol: "play.fill", size: size, action: model.startTimer)
                .disabled(countdown.duration == 0)
        case .running(let end):
            caption("Ends \(end.formatted(date: .omitted, time: .shortened))")
            Spacer(minLength: 0)
            secondary
            MainButton(title: "Pause", symbol: "pause.fill", size: size, action: model.pauseTimer)
        case .paused:
            caption("Paused")
            Spacer(minLength: 0)
            secondary
            MainButton(title: "Resume", symbol: "play.fill", size: size, action: model.resumeTimer)
        case .finished(let end):
            caption("Ended \(end.formatted(date: .omitted, time: .shortened))")
            Spacer(minLength: 0)
            Button("Dismiss", action: model.cancelTimer).buttonStyle(IslandButtonStyle())
            Button("Restart", action: model.startTimer).buttonStyle(IslandButtonStyle(kind: .filled, tint: Theme.orange))
        }
    }

    @ViewBuilder
    private var secondary: some View {
        IconButton(symbol: "xmark", label: "Cancel timer", action: model.cancelTimer)
        IconButton(symbol: "arrow.counterclockwise", label: "Restart timer", action: model.startTimer)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
    }
}

/// The digits choose which unit the tape sets.
private struct DurationHero: View {
    @Bindable var model: TimerModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(TimerUnit.allCases) { unit in
                let isSelected = unit == model.unit
                let value = unit.component(of: model.countdown.duration)
                Button { model.unit = unit } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(String(format: "%02d", value)).font(.islandHero)
                        Text(unit.symbol).font(.islandTitle)
                    }
                    .foregroundStyle(isSelected ? Theme.orange : Theme.secondary)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Set \(unit.name.lowercased())")
                .accessibilityLabel(unit.name)
                .accessibilityValue("\(value)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .fixedSize()
    }
}

private struct PresetButton: View {
    let minutes: Int
    let isSelected: Bool
    let isWide: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(isWide ? "\(minutes) min" : "\(minutes)m")
                .font(.islandCaption)
                .fixedSize()
                .foregroundStyle(isSelected ? Color.black : Theme.primary)
                .frame(width: isWide ? 54 : 30, height: 24)
                .background(isSelected ? Theme.primary : (isHovering ? Theme.raisedHover : Theme.raised), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(minutes) minutes")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct MainButton: View {
    let title: String
    let symbol: String
    let size: ActivitySize
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if size == .full {
                Label(title, systemImage: symbol)
            } else {
                Image(systemName: symbol).frame(width: 8)
            }
        }
        .buttonStyle(IslandButtonStyle(kind: .filled, tint: Theme.orange))
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct StopwatchPane: View {
    let model: TimerModel
    let size: ActivitySize

    private var isRunning: Bool { model.stopwatch.isRunning }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !isRunning)) { context in
            // The timeline date can trail a tap on pause or reset by a frame.
            let elapsed = model.stopwatch.elapsed(at: model.instant(isRunning ? context.date : model.now))
            TimerLayout(model: model, size: size) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(TimerFormat.clock(Int(elapsed))).font(.islandHero)
                    Text(TimerFormat.tenth(elapsed)).font(.islandValue).foregroundStyle(Theme.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Elapsed")
                .accessibilityValue(TimerFormat.spoken(Int(elapsed)))
            } middle: {
                Tape(position: elapsed, scale: TapeScale(unit: .second), tint: isRunning ? Theme.orange : Theme.secondary)
                    .accessibilityHidden(true)
            } controls: {
                Spacer(minLength: 0)
                Button("Reset", action: model.resetStopwatch)
                    .buttonStyle(IslandButtonStyle())
                    .disabled(elapsed == 0)
                MainButton(title: isRunning ? "Pause" : "Start", symbol: isRunning ? "pause.fill" : "play.fill", size: size,
                           action: isRunning ? model.pauseStopwatch : model.startStopwatch)
            }
        }
    }
}
