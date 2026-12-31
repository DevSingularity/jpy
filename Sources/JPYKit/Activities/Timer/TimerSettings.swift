import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct TimerSettings: View {
    let model: TimerModel
    @Bindable var preferences: Preferences

    private var options: TimerOptions { preferences.values.timerOptions }
    private static let minutes = FocusSession.limits.lowerBound / 60...FocusSession.limits.upperBound / 60

    var body: some View {
        Section("Focus rounds") {
            minutes("Focus", $preferences.values.focusMinutes)
            minutes("Break", $preferences.values.breakMinutes)
        }
        RoundCalendarSettings(keeper: model.keeper, options: $preferences.values.timerOptions)
        Section {
            Picker("Sound", selection: sound) {
                Text("None").tag(String?.none)
                ForEach(TimerOptions.sounds, id: \.self) { Text($0).tag(Optional($0)) }
            }
            Picker("What shows while closed", selection: $preferences.values.timerOptions.closedText) {
                ForEach(TimerOptions.ClosedText.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .disabled(!preferences.values.showsWhileClosed(.timer))
        } footer: {
            SectionNote("Up to \(TimerModel.limit) timers can run side by side. Right-click a running one to add the next, or type “timer 10 pasta” in Search. The one that ends first shows while closed.")
        }
        MoreSettings {
            Section {
                Picker("Long break", selection: $preferences.values.timerOptions.longBreakEvery) {
                    Text("Never").tag(0)
                    ForEach(2..<9) { Text("Every \($0) rounds").tag($0) }
                }
                if options.longBreakEvery > 0 { minutes("Long break length", $preferences.values.timerOptions.longBreakMinutes) }
                Toggle("Start breaks by themselves", isOn: $preferences.values.timerOptions.startsBreaks)
                Toggle(isOn: $preferences.values.timerOptions.holdsAlerts) {
                    Text("Hold alerts during focus")
                    Text("Agents, Pull requests, Countdowns and low device batteries wait until the round is over. Calls still come through.")
                }
            }
            Section {
                ForEach($preferences.values.timerOptions.presets) { $preset in
                    PresetRow(preset: $preset, minutes: Self.minutes) {
                        preferences.values.timerOptions.presets.removeAll { $0.id == preset.id }
                    }
                }
                Button("Add preset") { preferences.values.timerOptions.addPreset() }
                    .disabled(options.presets.count >= TimerOptions.presetLimit)
            } header: { Text("Your presets") } footer: {
                SectionNote("Up to \(TimerOptions.presetLimit). Press Focus on the tile, then one of them to start it.")
            }
        }
    }

    private func minutes(_ title: String, _ value: Binding<Int>) -> some View {
        LabeledContent(title) { Stepper("\(value.wrappedValue) min", value: value, in: Self.minutes).monospacedDigit() }
    }

    /// Choosing a sound plays it once.
    private var sound: Binding<String?> {
        Binding {
            preferences.values.timerSound ? options.endSound : nil
        } set: { name in
            preferences.values.timerSound = name != nil
            guard let name else { return }
            preferences.values.timerOptions.endSound = name
            model.playEndSound()
        }
    }
}

private struct PresetRow: View {
    @Binding var preset: FocusPreset
    let minutes: ClosedRange<Int>
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Name", text: $preset.name, prompt: Text("Name")).labelsHidden().textFieldStyle(.roundedBorder)
                Button("Remove \(preset.title)", systemImage: "minus.circle", action: remove).labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            HStack(spacing: 24) {
                length("Focus", $preset.focus)
                length("Break", $preset.rest)
            }
        }
        .monospacedDigit()
        .padding(.vertical, 2)
    }

    /// A labelled stepper takes the whole row in a form, so the label sits beside it.
    private func length(_ title: String, _ value: Binding<Int>) -> some View {
        HStack(spacing: 6) {
            Text("\(title) \(value.wrappedValue) min").foregroundStyle(.secondary)
            Stepper("\(title), \(value.wrappedValue) minutes", value: value, in: minutes).labelsHidden()
        }
    }
}
