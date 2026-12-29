import SwiftUI

/// Needs on the left, their components on the right. Either can be ticked.
struct WelcomeChoices: View {
    let model: WelcomeModel

    var body: some View {
        WelcomeRows(items: WelcomeNeed.allCases, height: 33) { need in
            // Set last to first, so the island ends on the first component of the need.
            Toggle(sources: need.components.reversed().map(binding), isOn: \.self) { Text(need.title) }
                .toggleStyle(.checkbox)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                ForEach(need.components) { activity in
                    Toggle(activity.title, systemImage: activity.symbol, isOn: binding(activity))
                        .toggleStyle(WelcomeChipStyle())
                        .help(activity.summary)
                }
            }
        }
    }

    private func binding(_ activity: ActivityID) -> Binding<Bool> {
        Binding { model.isChosen(activity) } set: { isOn in withAnimation(Theme.content) { model.set(activity, isOn) } }
    }
}

private struct WelcomeChipStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Chip(configuration: configuration) }
}

private struct Chip: View {
    let configuration: ToggleStyleConfiguration
    @State private var isHovering = false

    var body: some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .labelStyle(ChipLabel())
                .foregroundStyle(configuration.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(configuration.isOn ? AnyShapeStyle(Color.accentColor) : isHovering ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.quaternary), in: .capsule)
                .contentShape([.interaction, .focusEffect], .capsule)
        }
        .buttonStyle(PressedStyle())
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }

    private struct ChipLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 4) {
                configuration.icon.symbolRenderingMode(.monochrome).imageScale(.small)
                configuration.title
            }
            .font(.callout)
        }
    }

    private struct PressedStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.7 : 1) }
    }
}

struct WelcomePermissions: View {
    let model: WelcomeModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        if model.permissions.isEmpty {
            Image(systemName: "checkmark.circle").font(.system(size: 40, weight: .light)).foregroundStyle(.secondary).accessibilityHidden(true)
        } else {
            WelcomeRows(items: model.permissions, height: 68) { permission in
                Image(systemName: permission.symbol).font(.title2).foregroundStyle(.secondary).frame(width: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(permission.title).fontWeight(.medium)
                    Text(permission.reason(for: model.services.preferences.values))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 12)
                action(permission)
            }
            .task {
                guard !model.services.isDemo else { return }
                // macOS does not say when a switch in System Settings changes.
                while !Task.isCancelled {
                    model.refreshAccess()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    @ViewBuilder
    private func action(_ permission: WelcomePermission) -> some View {
        switch model.statuses[permission] ?? .notAsked {
        case .granted:
            Label("Allowed", systemImage: "checkmark").foregroundStyle(.secondary).accessibilityLabel("\(permission.title) allowed")
        case .notAsked:
            Button("Allow") { Task { await model.ask(for: permission) } }
                .disabled(model.asking != nil)
                .accessibilityLabel("Allow \(permission.title)")
        case .denied:
            Button("Open settings") { openURL(permission.settingsPage) }
                .help("macOS asks only once. Turn it on in System Settings.")
                .accessibilityLabel("Open settings for \(permission.title)")
        }
    }
}

struct WelcomeGestures: View {
    let model: WelcomeModel

    private var values: PreferenceValues { model.services.preferences.values }

    var body: some View {
        WelcomeRows(items: WelcomeGesture.available(in: values), height: 48) { gesture in
            let isDone = model.done.contains(gesture)
            Image(systemName: isDone ? "checkmark.circle.fill" : symbol(gesture))
                .font(.title3)
                .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .contentTransition(.opacity)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title(gesture)).fontWeight(.medium)
                Text(detail(gesture)).font(.callout).foregroundStyle(.secondary)
            }
            .spoken("\(title(gesture)). \(detail(gesture))", value: isDone ? "Done" : "Not tried yet")
            Spacer(minLength: 12)
            if let keys = keys(gesture) {
                Text(keys).font(.body).padding(.horizontal, 8).frame(height: 24).background(.quaternary, in: .rect(cornerRadius: 6))
            }
        }
        .animation(Theme.content, value: model.done)
        .accessibilityElement(children: .contain)
    }

    private func symbol(_ gesture: WelcomeGesture) -> String {
        switch gesture {
        case .open: "cursorarrow"
        case .pages: "arrow.left.and.right"
        case .customize: "contextualmenu.and.cursorarrow"
        case .search: "magnifyingglass"
        case .clipboard: "doc.on.clipboard"
        }
    }

    private func title(_ gesture: WelcomeGesture) -> String {
        switch gesture {
        case .open: values.opensOnHover ? "Point at it" : "Click it"
        case .pages: "Swipe sideways"
        case .customize: "Right-click a component"
        case .search: "Search"
        case .clipboard: "Clipboard history"
        }
    }

    private func detail(_ gesture: WelcomeGesture) -> String {
        switch gesture {
        case .open: values.opensOnHover ? "Or click it, or swipe down on it with two fingers." : "Or swipe down on it with two fingers."
        case .pages: "Two fingers on the open island change the page."
        case .customize: "Change what it shows, or remove it."
        case .search: "Apps, sums, files and commands, from any app."
        case .clipboard: "Everything you copied lately, from any app."
        }
    }

    private func keys(_ gesture: WelcomeGesture) -> String? {
        switch gesture {
        case .search: values.quickShortcut?.label
        case .clipboard: values.clipboardShortcut?.label
        default: nil
        }
    }
}

/// Rows in one rounded group, like System Settings.
private struct WelcomeRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let height: CGFloat
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider().padding(.leading, 12) }
                HStack(spacing: 8) { row(item) }
                    .padding(.horizontal, 12)
                    .frame(minHeight: height)
            }
        }
        .background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.quaternary, lineWidth: 0.5) }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
