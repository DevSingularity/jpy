import SwiftUI

struct AppearanceSettings: View {
    @Bindable var preferences: Preferences
    let navigation: SettingsNavigation
    @State private var hasCamera = true

    private var options: AppearanceOptions { preferences.values.appearanceOptions }

    var body: some View {
        Form {
            Section {
                AppearancePreview(options: options, hasCamera: hasCamera).listRowInsets(EdgeInsets())
            } footer: {
                Picker("Preview on a display", selection: $hasCamera) {
                    Text("With a camera").tag(true)
                    Text("Without").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .frame(maxWidth: .infinity)
            }
            Section("Looks") {
                HStack(spacing: 12) {
                    ForEach(Look.allCases) { look in LookCard(look: look, isSelected: options == look.options) { use(look) } }
                }
                .padding(.vertical, 4)
            }
            Section {
                Picker("Colours", selection: $preferences.values.appearanceOptions.colours) {
                    Text("Each its own").tag(AppearanceOptions.Colours.own)
                    Text("One for all").tag(AppearanceOptions.Colours.one)
                    Text("None").tag(AppearanceOptions.Colours.none)
                }
                if options.colours == .one {
                    LabeledContent("Colour") {
                        PigmentPicker(selection: Binding { options.accent } set: { preferences.values.appearanceOptions.accent = $0 ?? .mac }, first: .mac, firstTitle: "Same as this Mac")
                    }
                }
                Toggle("White while closed", isOn: $preferences.values.appearanceOptions.isWhiteWhileClosed)
                Picker("Letters", selection: $preferences.values.appearanceOptions.letters) {
                    Text("Rounded").tag(AppearanceOptions.Letters.rounded)
                    Text("Standard").tag(AppearanceOptions.Letters.standard)
                }
            } footer: {
                SectionNote(options.colours == .own ? "Every component has its colour on its own page. Warnings stay red and orange." : "Warnings stay red and orange. Dark colours are made light enough to read.")
            }
            Section {
                Picker("Surface", selection: outside(\.surface)) {
                    Text("Black").tag(AppearanceOptions.Surface.black)
                    Text("Graphite").tag(AppearanceOptions.Surface.graphite)
                }
                Picker("Shape", selection: outside(\.outline)) {
                    Text("Notch").tag(AppearanceOptions.Outline.notch)
                    Text("Floating").tag(AppearanceOptions.Outline.floating)
                }
                LabeledContent("Height") {
                    Stepper("\(Int(preferences.values.flatHeight)) pt", value: $preferences.values.flatHeight, in: 22...44)
                }
            } header: { Text("Displays without a camera") } footer: {
                SectionNote("Beside a camera jpy stays black, so the two look like one.")
            }
            MoreSettings {
                Section {
                    Toggle(isOn: $preferences.values.calmMotion) {
                        Text("Calm motion")
                        Text("Opens faster and plainer.")
                    }
                    LabeledContent {
                        Stepper("\(Int(preferences.values.notchHeightAdjustment)) pt", value: $preferences.values.notchHeightAdjustment, in: -6...12)
                    } label: {
                        Text("Extra height")
                        Text("Below the camera, on displays with a notch.")
                    }
                }
            }
            Section {} footer: {
                Button("Reset to defaults", action: reset)
                    .disabled(options == AppearanceOptions())
                    .help("Heights and motion stay as they are.")
                    .accessibilityLabel("Reset Appearance to its defaults")
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .formStyle(.grouped)
    }

    /// Shows the display it is about, or the change could not be seen.
    private func outside<Value>(_ path: WritableKeyPath<AppearanceOptions, Value>) -> Binding<Value> {
        Binding { options[keyPath: path] } set: {
            preferences.values.appearanceOptions[keyPath: path] = $0
            hasCamera = false
        }
    }

    private func use(_ look: Look) { change("\(look.title) is in use.") { $0 = look.options } }
    private func reset() { change("Appearance is back to its defaults.") { $0 = AppearanceOptions() } }

    private func change(_ message: String, _ body: (inout AppearanceOptions) -> Void) {
        navigation.perform(message, on: preferences, touching: { $0.hasPrefix("appearanceOptions.") }) { body(&$0.appearanceOptions) }
    }
}

/// Our own colours, and any other. nil is the first one, when that means "leave it".
struct PigmentPicker: View {
    @Binding var selection: Pigment?
    let first: Pigment
    let firstTitle: String

    private var hues: [Hue] { Hue.allCases.filter { .hue($0) != first && $0 != .brand } }

    private var custom: Binding<Color> {
        Binding { (selection ?? first).color } set: { selection = Pigment($0) }
    }

    var body: some View {
        HStack(spacing: 7) {
            swatch(first, title: firstTitle, isSelected: selection == nil || selection == first)
            Divider().frame(height: 16)
            ForEach(hues, id: \.self) { hue in swatch(.hue(hue), title: hue.rawValue.capitalized, isSelected: selection == .hue(hue)) }
            // jpy has a ColorPicker of its own, in Tools.
            SwiftUI.ColorPicker("Another colour", selection: custom, supportsOpacity: false).labelsHidden().help("Another colour")
        }
    }

    private func swatch(_ pigment: Pigment, title: String, isSelected: Bool) -> some View {
        Button { selection = pigment } label: {
            Circle().fill(pigment.color)
                .overlay { Circle().strokeBorder(.black.opacity(0.15), lineWidth: 0.5) }
                .frame(width: 18, height: 18)
                .padding(3)
                .overlay { if isSelected { Circle().strokeBorder(.primary, lineWidth: 2) } }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// For the page of a component. Only where each one has its own.
struct ComponentColour: View {
    let activity: ActivityID
    @Bindable var preferences: Preferences

    var body: some View {
        if let hue = activity.hue, preferences.values.appearanceOptions.colours == .own {
            LabeledContent("Colour") {
                PigmentPicker(selection: Binding { preferences.values.appearanceOptions.componentColours[activity] } set: { change($0, from: hue) },
                         first: .hue(hue), firstTitle: "The usual one")
            }
        }
    }

    private func change(_ pigment: Pigment?, from hue: Hue) {
        preferences.values.appearanceOptions.componentColours[activity] = pigment == .hue(hue) ? nil : pigment
    }
}
