import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct PrompterSettings: View {
    let model: PrompterModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            Picker("Scrolling", selection: Binding { preferences.values.prompterOptions.followsVoice } set: { model.setFollowsVoice($0) }) {
                Text("Steady speed").tag(false)
                Text("Follow my voice").tag(true)
            }
            LabeledContent("Speed") {
                Stepper("\(Int(preferences.values.prompterSpeed)) words a minute",
                        value: Binding { preferences.values.prompterSpeed } set: { model.setSpeed($0) }, in: Pace.speeds, step: Pace.step)
            }
            Picker("Size", selection: $preferences.values.prompterOptions.textSize) {
                Text("Small").tag(PrompterOptions.TextSize.small)
                Text("Medium").tag(PrompterOptions.TextSize.medium)
                Text("Large").tag(PrompterOptions.TextSize.large)
            }
        } footer: { note }
        MoreSettings { more }
    }

    private var more: some View {
        Section {
            Picker("Count down", selection: $preferences.values.prompterOptions.countdown) {
                ForEach(PrompterOptions.countdowns, id: \.self) { Text($0 == 0 ? "Off" : "\($0) seconds").tag($0) }
            }
            Toggle("Pause while I point at the text", isOn: $preferences.values.prompterOptions.pausesOnHover)
            Toggle(isOn: $preferences.values.prompterOptions.stopsAfterParts) {
                Text("Stop after each part")
                Text("For recording in takes. A part starts at a line with #, or at each paragraph when there is none.")
            }
            Toggle(isOn: $preferences.values.prompterOptions.usesClicker) {
                Text("Use a clicker")
                Text("Page Down starts the script, then goes to the next part. Page Up reads the part again. Your slides do not get these keys while a script is on screen.")
            }
            Picker("Column", selection: $preferences.values.prompterOptions.columnWidth) {
                Text("Narrow").tag(PrompterOptions.ColumnWidth.narrow)
                Text("Medium").tag(PrompterOptions.ColumnWidth.medium)
                Text("Wide").tag(PrompterOptions.ColumnWidth.wide)
            }
            Picker("Line spacing", selection: $preferences.values.prompterOptions.lineSpacing) {
                Text("Tight").tag(PrompterOptions.LineSpacing.tight)
                Text("Normal").tag(PrompterOptions.LineSpacing.normal)
                Text("Open").tag(PrompterOptions.LineSpacing.open)
            }
            Picker("Highlight", selection: $preferences.values.prompterOptions.highlight) {
                Text("Word").tag(PrompterOptions.Highlight.word)
                Text("Line").tag(PrompterOptions.Highlight.line)
            }
            Toggle(isOn: $preferences.values.prompterOptions.isMirrored) {
                Text("Mirror the text")
                Text("For teleprompter glass.")
            }
            Toggle(isOn: $preferences.values.prompterOptions.hidesFromScreenSharing) {
                Text("Hide from screen sharing")
                Text("While a script is open. macOS may ignore it, so try a test recording first.")
            }
        }
    }

    @ViewBuilder
    private var note: some View {
        if let problem = model.voiceProblem {
            SectionNote("\(problem.title). \(problem.message)")
        } else if preferences.values.prompterOptions.followsVoice {
            SectionNote("The microphone is on only while playing. Your voice never leaves this Mac.")
        } else {
            SectionNote("Following your voice needs the microphone and speech recognition.")
        }
    }
}
