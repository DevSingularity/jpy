import SwiftUI

/// Needs on the left, their components on the right. Either can be ticked.
struct WelcomeChoices: View {
    let model: WelcomeModel

    var body: some View {
        WelcomeRows(items: WelcomeNeed.allCases, height: 33) { need in
            // Set last to first, so the island ends on the first component of the need.
            Toggle(sources: need.components.reversed().map { binding($0, need) }, isOn: \.self) { Text(need.title) }
                .toggleStyle(.checkbox)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if need == .zones, model.isChosen(.clocks, for: .zones) { CityButton(model: model) }
                ForEach(need.components) { activity in
                    Toggle(activity.title, systemImage: activity.symbol, isOn: binding(activity, need))
                        .toggleStyle(WelcomeChipStyle())
                        .help(activity.summary)
                }
            }
        }
    }

    private func binding(_ activity: ActivityID, _ need: WelcomeNeed) -> Binding<Bool> {
        Binding { model.isChosen(activity, for: need) } set: { isOn in withAnimation(Theme.content) { model.set(activity, isOn, for: need) } }
    }
}

/// Asks where the other people are.
private struct CityButton: View {
    let model: WelcomeModel
    @State private var isPicking = false

    var body: some View {
        Button(model.city?.city ?? "Choose their city…") { isPicking = true }
            .controlSize(.small)
            .accessibilityLabel(model.city.map { "Their city, \($0.city)" } ?? "Choose their city")
            .popover(isPresented: $isPicking, arrowEdge: .bottom) {
                WelcomeCityPicker(clocks: model.services.clocks) { place in
                    model.setCity(place)
                    isPicking = false
                }
            }
    }
}

struct WelcomeCityPicker: View {
    let clocks: ClocksModel
    let pick: (ClockPlace) -> Void
    @State private var query = ""

    private var results: [ClockZoneOption] { ClockZones.search(query, excluding: [], limit: 5) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Their city", text: $query, prompt: Text("Mumbai, India or PST"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { if let first = results.first { pick(first.place) } }
            if results.isEmpty { Text("No city found. Try a bigger one nearby.").foregroundStyle(.secondary) }
            ForEach(results) { option in
                Button { pick(option.place) } label: {
                    HStack {
                        Text(option.city)
                        Text(option.region).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text(clocks.previewTime(for: option)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .lineLimit(1)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(option.city), \(option.region)")
            }
        }
        .padding(12)
        .frame(width: 300, height: 180, alignment: .top)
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
                .padding(.horizontal, 6)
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
            .fixedSize()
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
                    Text(permission.reason(for: model.services.preferences.values, status: model.statuses[permission] ?? .notAsked))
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
            Button("Open System Settings") { openURL(permission.settingsPage) }
                .help("macOS asks only once. Turn it on in System Settings.")
                .accessibilityLabel("Open System Settings for \(permission.title)")
        }
    }
}

struct WelcomeGestures: View {
    let model: WelcomeModel

    private var values: PreferenceValues { model.services.preferences.values }

    var body: some View {
        VStack(spacing: 12) {
            gestures.fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Toggle("Open at login", isOn: Binding { model.opensAtLogin } set: { model.setOpensAtLogin($0) }).toggleStyle(.checkbox)
                    if let problem = model.login.problem {
                        Caution(problem, isError: true).padding(.leading, 20)
                    } else {
                        note("jpy is there again after a restart. Set only when you click Done.")
                    }
                }
                if values.running.contains(.clipboard) { copies }
                Text("Right-click a component to change or remove it. Settings and Quit are under the jpy icon in the menu bar. No icon there? Open jpy again and Settings opens.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12)
            Spacer(minLength: 0)
        }
    }

    private var copies: some View {
        @Bindable var preferences = model.services.preferences
        return VStack(alignment: .leading, spacing: 2) {
            Toggle("Keep what I copy", isOn: $preferences.values.clipboardOptions.keepsHistory).toggleStyle(.checkbox)
            if model.services.clipboard.isBlocked {
                HStack(spacing: 6) {
                    note("macOS blocks it. Allow jpy under Paste from Other Apps.")
                    Link("Open System Settings", destination: ClipboardAccess.settings).font(.callout)
                }
            } else {
                note("For \(values.clipboardDays) days, on this Mac only. What password managers mark as private is left out.")
            }
        }
    }

    private func note(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(.secondary).padding(.leading, 20) }

    /// The shortcut of a gesture, when another app has it.
    private func taken(_ gesture: WelcomeGesture) -> (action: HotKeyCenter.Action, key: HotKey)? {
        let action: HotKeyCenter.Action? = gesture == .search ? .quick : gesture == .clipboard ? .clipboard : nil
        guard let action, model.services.quick.unavailableShortcuts.contains(action), let key = values[shortcut: action] else { return nil }
        return (action, key)
    }

    private var gestures: some View {
        WelcomeRows(items: WelcomeGesture.available(in: values), height: 48) { gesture in
            let isDone = model.done.contains(gesture), taken = taken(gesture)
            Image(systemName: isDone ? "checkmark.circle.fill" : symbol(gesture))
                .font(.title3)
                .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .contentTransition(.opacity)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title(gesture)).fontWeight(.medium)
                Text(detail(gesture)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .spoken("\(title(gesture)). \(detail(gesture))", value: isDone ? "Done" : "Not tried yet")
            Spacer(minLength: 12)
            if let taken, let free = model.services.quick.freeShortcuts[taken.action], !free.isEmpty {
                ShortcutOffers(title: title(gesture), free: free) { model.services.preferences.values[shortcut: taken.action] = $0 }
            } else if let keys = keys(gesture) {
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
        case .files: "tray.and.arrow.down"
        case .search: "magnifyingglass"
        case .clipboard: "doc.on.clipboard"
        }
    }

    private func title(_ gesture: WelcomeGesture) -> String {
        switch gesture {
        case .open: values.opensOnHover ? "Point at it" : "Click it"
        case .pages: "Swipe sideways"
        case .files: "Drag a file to it"
        case .search: "Search"
        case .clipboard: "Clipboard history"
        }
    }

    private func detail(_ gesture: WelcomeGesture) -> String {
        if let key = taken(gesture)?.key { return "\(ShortcutOffers.problem(key)) Pick a free one.\n\(ShortcutOffers.wayBack(key))" }
        return switch gesture {
        case .open: values.opensOnHover ? "Or click it, or swipe down on it with two fingers." : "Or swipe down on it with two fingers."
        case .pages: "Two fingers on the open notch change the page."
        case .files: "Drop it there for later, and drag it out in any app."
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
                    .padding(.vertical, 5)
                    .frame(minHeight: height)
            }
        }
        .background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.quaternary, lineWidth: 0.5) }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
