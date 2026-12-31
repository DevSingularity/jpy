import SwiftUI

/// Presets or focus rounds, then Start.
struct TimerSetupControls: View {
    @Bindable var model: TimerModel
    let size: ActivitySize

    private var isFull: Bool { size == .full }
    private var presets: [Int] { isFull ? TimerModel.presets : TimerModel.fewPresets }

    var body: some View {
        if model.setsRound, model.isNaming {
            TimerNameField(question: RoundNameButton.question, text: $model.name, submit: model.startFocus) { model.isNaming = false }.padding(.trailing, 4)
        } else {
            choices
        }
        MainButton(title: "Start", symbol: "play.fill", size: size, action: model.setsRound ? model.startFocus : model.startTimer)
            .disabled(!model.setsRound && model.shown.duration == 0)
    }

    @ViewBuilder
    private var choices: some View {
        if model.isAdding { IconButton(symbol: "chevron.left", label: "Back to your timers") { _ = model.escape() } }
        if model.offersRound {
            SetupChip(title: "Focus", width: 52, isSelected: model.isFocusing) { model.isFocusing.toggle() }
                .help(model.isFocusing ? "Back to a single timer" : "Rounds of focus with a break after each")
        }
        if model.setsRound {
            if model.options.presets.isEmpty {
                FocusTotal(model: model, detail: isFull ? .rounds : .today).padding(.leading, 6)
                Spacer(minLength: 0)
                RoundNameButton(model: model, isFull: isFull)
            } else {
                if isFull { Rectangle().fill(Theme.track).frame(width: 1, height: 16).padding(.horizontal, 4) }
                PresetPicker(model: model, isFull: isFull).layoutPriority(1)
                Spacer(minLength: 0)
                RoundNameButton(model: model, isFull: isFull)
                ViewThatFits(in: .horizontal) {
                    FocusTotal(model: model, detail: isFull ? .today : .none).padding(.trailing, isFull ? 4 : 0)
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        } else {
            ForEach(presets, id: \.self) { minutes in
                SetupChip(title: isFull ? "\(minutes) min" : "\(minutes)m", width: isFull ? 54 : 40, isSelected: model.shown.duration == minutes * 60) {
                    model.startTimer(minutes: minutes)
                }
                .help(minutes == 1 ? "Start 1 minute" : "Start \(minutes) minutes")
                .accessibilityLabel(minutes == 1 ? "Start 1 minute" : "Start \(minutes) minutes")
            }
        }
        if !model.setsRound { Spacer(minLength: 0) }
    }
}

/// Finished focus today: the time spent and, where there is room, the rounds.
struct FocusTotal: View {
    enum Detail { case rounds, today, none }

    let model: TimerModel
    var detail = Detail.today

    private var rounds: Int { model.roundsToday }
    /// Rounds from before jpy kept their length have no time.
    private var time: String? { model.secondsToday >= 60 ? TimerFormat.total(model.secondsToday) : nil }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(rounds > 0 ? Theme.orange : Theme.tertiary)
            Text(text).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .fixedSize()
        .help(spoken)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var text: String {
        guard let time else { return "\(rounds) today" }
        return switch detail {
        case .rounds where rounds > 0: "\(time) in \(rounds) \(rounds == 1 ? "round" : "rounds")"
        case .rounds, .today: "\(time) today"
        case .none: time
        }
    }

    private var spoken: String {
        let count = rounds == 1 ? "1 focus round today" : "\(rounds) focus rounds today"
        return time == nil ? count : "\(count), \(TimerFormat.spoken(model.secondsToday))"
    }
}

/// Your own presets, side by side where they fit and in a menu where they do not.
private struct PresetPicker: View {
    let model: TimerModel
    let isFull: Bool

    var body: some View {
        if isFull {
            ForEach(model.options.presets) { preset in
                SetupChip(title: preset.title, isSelected: model.preset == preset) { model.startFocus(preset) }
                    .help("Start \(lengths(preset))")
                    .accessibilityLabel("Start \(preset.title)")
            }
        } else {
            Menu {
                ForEach(model.options.presets) { preset in
                    Button("Start \(preset.title), \(lengths(preset))") { model.startFocus(preset) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.preset?.title ?? "Presets").font(.islandBody).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
                }
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 10)
                .frame(height: 28)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(ChipStyle(radius: 14))
            .accessibilityLabel("Focus preset")
            .accessibilityValue(model.preset?.title ?? "None")
        }
    }

    private func lengths(_ preset: FocusPreset) -> String { "\(preset.focus) focus, \(preset.rest) break" }
}

/// Sized to its words unless it gets a width.
private struct SetupChip: View {
    let title: String
    var width: CGFloat?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.islandBody)
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color.black : Theme.primary)
                .padding(.horizontal, width == nil ? 12 : 0)
                .frame(width: width, height: 28)
        }
        .buttonStyle(ChipStyle(fill: isSelected ? Theme.primary : Theme.raised, hover: isSelected ? Theme.primary.opacity(0.88) : Theme.raisedHover, radius: 14))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The digits choose which unit the tape sets.
struct DurationHero: View {
    @Bindable var model: TimerModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TimerUnit.allCases) { unit in
                let value = unit.component(of: model.shown.duration)
                HeroPart(value: String(format: "%02d", value), unit: unit.symbol, label: unit.name, isSelected: unit == model.unit) { model.unit = unit }
            }
        }
        .padding(.leading, -2)
    }
}

struct FocusHero: View {
    @Bindable var model: TimerModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            parts(namesBoth: true)
            parts(namesBoth: false)
        }
    }

    /// Two long lengths leave room for the name of the selected one only.
    private func parts(namesBoth: Bool) -> some View {
        HStack(spacing: 2) {
            HeroPart(value: "\(model.focusMinutes)", unit: namesBoth || !model.setsBreak ? "focus" : "", label: "Focus minutes", isSelected: !model.setsBreak) { model.setsBreak = false }
            HeroPart(value: "\(model.breakMinutes)", unit: namesBoth || model.setsBreak ? "break" : "", label: "Break minutes", isSelected: model.setsBreak) { model.setsBreak = true }
        }
        .padding(.leading, -2)
    }
}

private struct HeroPart: View {
    let value: String
    let unit: String
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.islandHero).contentTransition(.numericText()).animation(Theme.content, value: value)
                Text(unit).font(.islandTitle)
            }
            .fixedSize()
            .foregroundStyle(isSelected ? Theme.orange : Theme.secondary)
            .padding(.horizontal, 2)
            .frame(height: 40)
        }
        .buttonStyle(ChipStyle(fill: .clear, hover: Theme.raised, radius: 8))
        .help("Set \(label.lowercased())")
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
