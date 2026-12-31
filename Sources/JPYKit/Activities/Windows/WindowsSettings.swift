import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct WindowsSettings: View {
    let model: WindowsModel
    @Bindable var preferences: Preferences
    @State private var showsLayouts = false
    @State private var showsAllShortcuts = false

    private var options: Binding<WindowsOptions> { $preferences.values.windowsOptions }

    var body: some View {
        Section {
            LabeledContent("Space between windows") {
                Stepper(options.wrappedValue.gap == 0 ? "None" : "\(options.wrappedValue.gap) pt", value: options.gap, in: WindowsOptions.gaps, step: 2)
            }
        }
        layouts
        ScenesSettings(model: model)
        shortcuts
    }

    // MARK: Layouts

    private var layouts: some View {
        Section {
            DisclosureGroup(isExpanded: $showsLayouts) {
                ForEach(options.wrappedValue.layouts) { action in
                    HStack(spacing: 10) {
                        diagram(action)
                        Text(action.title)
                        Spacer()
                        OrderButtons(item: action, title: action.title, list: options.layouts) { options.wrappedValue.hide(action) }
                    }
                }
                HStack {
                    Menu("Add layout") {
                        ForEach(options.wrappedValue.hiddenLayouts) { action in
                            Button(action.title) { options.wrappedValue.show(action) }
                        }
                    }
                    .fixedSize()
                    .disabled(options.wrappedValue.hiddenLayouts.isEmpty || options.wrappedValue.layouts.count >= WindowsOptions.layoutLimit)
                    Spacer()
                    Button("Use the standard set") { options.wrappedValue.layouts = WindowAction.standard }
                        .disabled(options.wrappedValue.layouts == WindowAction.standard)
                }
            } label: {
                HStack {
                    Text("Layouts on the tile")
                    Spacer()
                    Text("\(options.wrappedValue.layouts.count)").foregroundStyle(.secondary)
                }
            }
        } footer: {
            SectionNote("Up to \(WindowsOptions.layoutLimit), and fewer get larger buttons. Search finds every one.")
        }
    }

    private func diagram(_ action: WindowAction) -> some View {
        WindowDiagram(action: action, size: CGSize(width: 29, height: 18), fill: AnyShapeStyle(.secondary), outline: .secondary, gap: options.wrappedValue.gap).accessibilityHidden(true)
    }

    // MARK: Shortcuts

    private static let common: [WindowAction] = [.leftHalf, .rightHalf, .topHalf, .bottomHalf, .fill, .centre, .nextDisplay, .restore]

    private var shortcuts: some View {
        Section {
            ForEach(Self.common, content: recorder)
            DisclosureGroup("More layouts", isExpanded: $showsAllShortcuts) {
                ForEach(WindowAction.allCases.filter { !Self.common.contains($0) }, content: recorder)
            }
            if !options.wrappedValue.shortcuts.isEmpty {
                Toggle(isOn: options.cyclesSizes) {
                    Text("Press again for the next size")
                    Text("Half, then a third, then two thirds.")
                }
                Button("Clear all") { options.wrappedValue.shortcuts = [:] }
            }
        } header: { Text("Shortcuts") } footer: {
            SectionNote(model.isInUse ? "They move the front window in any app." : "They work once Windows is on a page or in the header.")
        }
    }

    private func recorder(_ action: WindowAction) -> some View {
        ShortcutRecorder(title: action.title, key: options.shortcuts[action],
                         others: preferences.values.namedShortcuts(except: .window(action)),
                         isUnavailable: model.unavailableShortcuts.contains(action), pause: model.pauseShortcuts)
    }
}
