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
            Picker("Count down", selection: $preferences.values.prompterOptions.countdown) {
                ForEach(PrompterOptions.countdowns, id: \.self) { Text($0 == 0 ? "Off" : "\($0) seconds").tag($0) }
            }
            Toggle(isOn: $preferences.values.prompterOptions.pausesOnHover) {
                Text("Pause when I point at the text")
                Text("It carries on when the pointer leaves.")
            }
        } header: { Text("Reading") } footer: { note }
        Section("Text") {
            Picker("Size", selection: $preferences.values.prompterOptions.textSize) {
                Text("Small").tag(PrompterOptions.TextSize.small)
                Text("Medium").tag(PrompterOptions.TextSize.medium)
                Text("Large").tag(PrompterOptions.TextSize.large)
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
                Text("For teleprompter glass in front of a camera.")
            }
        }
        Section {
            Toggle(isOn: $preferences.values.prompterOptions.hidesFromScreenSharing) {
                Text("Hide from screen sharing")
                Text("Asks macOS to leave jpy out while a script is open. macOS may ignore it, so check with a test recording first.")
            }
        }
    }

    @ViewBuilder
    private var note: some View {
        if let problem = model.voiceProblem {
            SectionNote("\(problem.title). \(problem.message)")
        } else if preferences.values.prompterOptions.followsVoice {
            SectionNote("The microphone is on from when you press play until you pause or close the script. Your voice is recognized on this Mac and never sent anywhere.")
        } else {
            SectionNote("Following your voice needs the microphone and speech recognition.")
        }
    }
}
