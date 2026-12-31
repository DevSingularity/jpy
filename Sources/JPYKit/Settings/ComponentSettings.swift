import SwiftUI

/// One component: a live preview, where it shows, and its own options.
struct ComponentSettings: View {
    let activity: ActivityID
    let services: Services
    let navigation: SettingsNavigation
    @State private var size = ActivitySize.half

    private var preferences: Preferences { services.preferences }

    var body: some View {
        Form {
            Section {
                ComponentPreview(activity: activity, size: size, services: services)
                    .listRowInsets(EdgeInsets())
            } footer: {
                Picker("Preview size", selection: $size) {
                    Text("Half a page").tag(ActivitySize.half)
                    Text("Whole page").tag(ActivitySize.full)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .frame(maxWidth: .infinity)
            }
            Section {
                Toggle("On a page", isOn: isOnPage)
                    .disabled(!preferences.values.isOnPage(activity) && !preferences.values.hasRoom)
                if ActivityID.closedChoices.contains(activity) {
                    Toggle(isOn: services.showsWhileClosed(activity)) {
                        Text("While closed")
                        if let replaced = preferences.values.replacedWhileClosed(by: activity) { Text("Takes the place of \(replaced.title).") }
                    }
                }
                ComponentColour(activity: activity, preferences: preferences)
                TypedExamples(activity: activity, shortcut: preferences.values.quickShortcut)
            } header: { Text("Where it shows") }
            services.options(for: activity)
            StandaloneSettings(activity: activity, quick: services.quick, preferences: preferences)
            Section {} footer: {
                Button("Reset to defaults", action: reset)
                    .disabled(!isChanged)
                    .help("What you added yourself stays, such as names and places.")
                    .accessibilityLabel("Reset \(activity.title) to its defaults")
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .formStyle(.grouped)
    }

    private var isChanged: Bool { !preferences.values.customized(activity).isEmpty || preferences.values.appearanceOptions.componentColours[activity] != nil }

    private func reset() {
        navigation.perform("\(activity.title) is back to its defaults. What you added is still here.", on: preferences, touching: { activity.owns($0) || $0 == "appearanceOptions.ownColours" }) {
            $0.reset(activity)
        }
    }

    private var isOnPage: Binding<Bool> {
        Binding { preferences.values.isOnPage(activity) } set: { shows in
            shows ? preferences.values.add(activity) : preferences.values.takeOffPages(activity)
        }
    }
}

/// The real tile with the real settings, so a change shows at once. It takes no clicks.
private struct ComponentPreview: View {
    let activity: ActivityID
    let size: ActivitySize
    let services: Services

    private var width: CGFloat { size == .full ? Theme.fullWidth : Theme.halfWidth }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            tile(scale: 1)
            tile(scale: 0.84)
            tile(scale: 0.66)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.margin)
        // Forms keep a margin around rows, which would frame the picture twice.
        .background { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.ink).padding(-10) }
        .onAppear { services.viewAppeared(activity) }
        .onDisappear { services.viewDisappeared(activity) }
    }

    private func tile(scale: CGFloat) -> some View {
        // Views with the same id stop ViewThatFits with a crash. A stack keeps an id inside a component to itself.
        ZStack { services.view(for: activity, size: size) }
            .foregroundStyle(Theme.primary)
            .environment(\.colorScheme, .dark)
            .frame(width: width, height: Theme.contentHeight)
            .scaleEffect(scale)
            .frame(width: width * scale, height: Theme.contentHeight * scale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension Services {
    /// Form sections with a component's own options.
    @ViewBuilder
    func options(for activity: ActivityID) -> some View {
        switch activity {
        case .calendar: CalendarSettings(model: calendar, preferences: preferences)
        case .weather: WeatherSettings(model: weather, preferences: preferences)
        case .agents: AgentsSettings(model: agents)
        case .clipboard: ClipboardSettings(model: clipboard, preferences: preferences)
        case .timer: TimerSettings(model: timer, preferences: preferences)
        case .shelf: ShelfSettings(model: shelf, preferences: preferences)
        case .system: SystemSettings(model: system, preferences: preferences)
        case .mirror: MirrorSettings(model: mirror, preferences: preferences)
        case .tasks: TasksSettings(model: tasks, preferences: preferences)
        case .pulls: PullsSettings(model: pulls, preferences: preferences)
        case .notes: NotesSettings(model: notes, preferences: preferences)
        case .clocks: ClocksSettings(model: clocks, preferences: preferences)
        case .tools: ToolsSettings(model: tools, preferences: preferences)
        case .windows: WindowsSettings(model: windows, preferences: preferences)
        case .prompter: PrompterSettings(model: prompter, preferences: preferences)
        case .script: ScriptSettings(model: script, preferences: preferences)
        case .countdown: CountdownSettings(model: countdown, preferences: preferences)
        case .capture: CaptureSettings(model: capture, preferences: preferences)
        case .devices: DevicesSettings(model: devices, preferences: preferences)
        }
    }
}
