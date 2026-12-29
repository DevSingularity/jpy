import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct WindowsSettings: View {
    let model: WindowsModel
    @Bindable var preferences: Preferences
    @State private var showsLayouts = false
    @State private var showsAllShortcuts = false

    private var options: Binding<WindowsOptions> { $preferences.values.windowsOptions }

    var body: some View {
        dragging
        Section("Snapping") {
            LabeledContent("Space between windows") {
                Stepper(options.wrappedValue.gap == 0 ? "None" : "\(options.wrappedValue.gap) pt", value: options.gap, in: WindowsOptions.gaps, step: 2)
            }
        }
        layouts
        shortcuts
    }

    // MARK: Dragging

    private var dragging: some View {
        Section {
            Toggle("Drag windows from anywhere", isOn: options.dragsWindows)
            if options.wrappedValue.dragsWindows {
                Picker("While holding", selection: options.dragModifier) {
                    ForEach(DragModifier.allCases) { Text($0.title).tag($0) }
                }
                status
            } else if case .gaveUp(let reason) = model.dragStatus {
                Text(reason == .escape ? "Turned off because you held Escape. Turn it on to drag again."
                     : "Turned off because macOS interrupted it several times. Clicks work as usual. Turn it on to try again.")
                    .font(.callout).foregroundStyle(.orange)
            }
        } header: { Text("Dragging") } footer: {
            SectionNote("Hold the keys and drag to move a window, or right-drag to resize it from the nearest corner. Double-click to fill the display, and again to restore. A click without a drag still reaches the app. If the pointer ever misbehaves, hold Escape for two seconds to turn this off.")
        }
    }

    @ViewBuilder
    private var status: some View {
        if !model.isInUse {
            Text("Add Windows to a page or the header first.").font(.callout).foregroundStyle(.orange)
        } else if model.dragStatus == .needsAccess {
            LabeledContent {
                Button("Allow access", action: model.requestAccess)
            } label: {
                Text("Needs Accessibility")
                Text("macOS asks for this before an app can move windows.")
            }
        } else if model.dragStatus == .refused {
            Text("macOS did not allow it. Turn jpy off and on again under Accessibility in Privacy & Security.").font(.callout).foregroundStyle(.orange)
        }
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
                LabeledContent("Layouts on the tile", value: "\(options.wrappedValue.layouts.count)")
            }
        } header: { Text("Tile") } footer: {
            SectionNote("Fewer layouts get larger buttons. The tile has room for \(WindowsOptions.layoutLimit). Search always finds every one.")
        }
    }

    private func diagram(_ action: WindowAction) -> some View {
        WindowDiagram(action: action, size: CGSize(width: 29, height: 18), fill: AnyShapeStyle(.secondary), outline: .secondary, gap: options.wrappedValue.gap)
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
