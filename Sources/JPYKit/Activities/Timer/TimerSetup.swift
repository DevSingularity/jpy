import SwiftUI

/// Presets or focus rounds, then Start.
struct TimerSetupControls: View {
    @Bindable var model: TimerModel
    let size: ActivitySize

    private var isFull: Bool { size == .full }
    private var presets: [Int] { isFull ? TimerModel.presets : TimerModel.fewPresets }

    var body: some View {
        chip("Focus", width: 52, isSelected: model.isFocusing) { model.isFocusing.toggle() }
            .help(model.isFocusing ? "Back to a single timer" : "Rounds of focus with a break after each")
        if model.isFocusing {
            RoundCount(rounds: model.roundsToday).padding(.leading, 6)
        } else {
            ForEach(presets, id: \.self) { minutes in
                chip(isFull ? "\(minutes) min" : "\(minutes)m", width: isFull ? 54 : 40, isSelected: model.countdown.duration == minutes * 60) {
                    model.setDuration(minutes * 60)
                }
                .accessibilityLabel("\(minutes) minutes")
            }
        }
        Spacer(minLength: 0)
        MainButton(title: "Start", symbol: "play.fill", size: size, action: model.isFocusing ? model.startFocus : model.startTimer)
            .disabled(!model.isFocusing && model.countdown.duration == 0)
    }

    private func chip(_ title: String, width: CGFloat, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.islandBody).fixedSize().foregroundStyle(isSelected ? Color.black : Theme.primary).frame(width: width, height: 28)
        }
        .buttonStyle(ChipStyle(fill: isSelected ? Theme.primary : Theme.raised, hover: isSelected ? Theme.primary.opacity(0.88) : Theme.raisedHover, radius: 14))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Finished focus rounds today.
struct RoundCount: View {
    let rounds: Int

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(rounds > 0 ? Theme.orange : Theme.tertiary)
            Text("\(rounds) today").font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rounds == 1 ? "1 focus round today" : "\(rounds) focus rounds today")
    }
}

/// The digits choose which unit the tape sets.
struct DurationHero: View {
    @Bindable var model: TimerModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TimerUnit.allCases) { unit in
                let value = unit.component(of: model.countdown.duration)
                HeroPart(value: String(format: "%02d", value), unit: unit.symbol, label: unit.name, isSelected: unit == model.unit) { model.unit = unit }
            }
        }
        .padding(.leading, -2)
    }
}

struct FocusHero: View {
    @Bindable var model: TimerModel

    var body: some View {
        HStack(spacing: 2) {
            HeroPart(value: "\(model.focusMinutes)", unit: "focus", label: "Focus minutes", isSelected: !model.setsBreak) { model.setsBreak = false }
            HeroPart(value: "\(model.breakMinutes)", unit: "break", label: "Break minutes", isSelected: model.setsBreak) { model.setsBreak = true }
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
