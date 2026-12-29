import ServiceManagement
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, library, pages, connections, search, clipboard, calendar, weather, agents, alerts, about

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .library: "square.grid.2x2"
        case .pages: "rectangle.split.2x1"
        case .connections: "link"
        case .search: "magnifyingglass"
        case .clipboard: "doc.on.clipboard"
        case .calendar: "calendar"
        case .weather: "cloud.sun"
        case .agents: "terminal"
        case .alerts: "speaker.wave.2"
        case .about: "info.circle"
        }
    }
}

@MainActor @Observable
final class SettingsNavigation {
    var section = SettingsSection.general
}

struct SettingsView: View {
    let services: Services
    @Bindable var navigation: SettingsNavigation

    private var selection: Binding<SettingsSection?> {
        Binding { navigation.section } set: { if let section = $0 { navigation.section = section } }
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: selection) { item in
                Label(item.title, systemImage: item.symbol).tag(item)
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            detail.navigationTitle(navigation.section.title)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch navigation.section {
        case .general: Form { GeneralSettings(preferences: services.preferences) }.formStyle(.grouped)
        case .library: LibraryView(preferences: services.preferences, connections: services.connections) { navigation.section = .connections }
        case .connections: Form { ConnectionsSettings(connections: services.connections) }.formStyle(.grouped)
        case .search: Form { QuickSettings(model: services.quick, preferences: services.preferences) }.formStyle(.grouped)
        case .clipboard: Form { ClipboardSettings(model: services.clipboard, preferences: services.preferences) }.formStyle(.grouped)
        case .pages: Form { PagesSettings(preferences: services.preferences) }.formStyle(.grouped)
        case .calendar: Form { CalendarSettings(model: services.calendar, preferences: services.preferences) }.formStyle(.grouped)
        case .weather: Form { WeatherSettings(model: services.weather, preferences: services.preferences) }.formStyle(.grouped)
        case .agents: Form { AgentsSettings(model: services.agents) }.formStyle(.grouped)
        case .alerts: Form { HUDSettings(monitor: services.hardware, preferences: services.preferences) }.formStyle(.grouped)
        case .about: AboutView()
        }
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Section("Startup") {
            Toggle("Open at login", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, enabled in setLoginItem(enabled) }
            if let loginError { Text(loginError).font(.callout).foregroundStyle(.red) }
        }
        Section {
            Toggle("Open on hover", isOn: $preferences.values.opensOnHover)
            LabeledContent("Hover delay") {
                HStack {
                    Slider(value: $preferences.values.hoverDelay, in: 0...1)
                    Text(preferences.values.hoverDelay, format: .number.precision(.fractionLength(2))).monospacedDigit().frame(width: 34)
                    Text("s")
                }
            }
            .disabled(!preferences.values.opensOnHover)
        } header: { Text("Opening") } footer: {
            SectionNote("You can always click the notch or swipe down on it with two fingers.")
        }
        Section("Behaviour") {
            Toggle("Calm motion", isOn: $preferences.values.calmMotion)
            Toggle("Hide in fullscreen", isOn: $preferences.values.hidesInFullscreen)
            Picker("Show on", selection: $preferences.values.display) {
                Text("Display with a notch").tag(DisplayChoice.notch)
                Text("Main display").tag(DisplayChoice.main)
            }
        }
        Section {
            LabeledContent("With a notch") {
                Stepper("\(Int(preferences.values.notchHeightAdjustment)) pt", value: $preferences.values.notchHeightAdjustment, in: -6...12)
            }
            LabeledContent("Without a notch") {
                Stepper("\(Int(preferences.values.flatHeight)) pt", value: $preferences.values.flatHeight, in: 22...44)
            }
        } header: { Text("Height") } footer: {
            SectionNote("With a notch, this is added to the height of the camera housing.")
        }
    }

    private func setLoginItem(_ enabled: Bool) {
        guard enabled != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            enabled ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister()
            loginError = nil
        } catch {
            loginError = "Could not change the login item. \(error.localizedDescription)"
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct PagesSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            ForEach($preferences.values.pages) { $page in
                HStack {
                    ActivityPicker(title: "Left", selection: $page.left, excluding: page.right)
                    Picker("Right", selection: $page.right) {
                        Text("Whole page").tag(ActivityID?.none)
                        ForEach(ActivityID.allCases.filter { $0 != page.left }) { Text($0.title).tag(Optional($0)) }
                    }
                    .labelsHidden()
                    Spacer()
                    Button("Move up", systemImage: "chevron.up") { move(page, by: -1) }
                        .disabled(page.id == preferences.values.pages.first?.id)
                    Button("Move down", systemImage: "chevron.down") { move(page, by: 1) }
                        .disabled(page.id == preferences.values.pages.last?.id)
                    Button("Remove page", systemImage: "minus.circle") {
                        preferences.values.pages.removeAll { $0.id == page.id }
                    }
                    .disabled(preferences.values.pages.count == 1)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
            Button("Add page") { preferences.values.pages.append(Page(left: .calendar, right: .timer)) }
                .disabled(preferences.values.pages.count >= PreferenceValues.pageLimit)
        } header: { Text("Pages") } footer: {
            SectionNote("Swipe sideways with two fingers to change pages. You can have up to eight.")
        }
        Section {
            ForEach(ActivityID.allCases) { activity in
                Toggle(activity.title, systemImage: activity.symbol, isOn: membership(of: activity, in: \.pinned, limit: 4))
            }
        } header: { Text("Header shortcuts") } footer: { SectionNote("Up to four.") }
        Section {
            ForEach([ActivityID.timer, .agents, .calendar]) { activity in
                Toggle(activity.title, systemImage: activity.symbol, isOn: membership(of: activity, in: \.compactOrder, limit: 3))
            }
            if preferences.values.compactOrder.count > 1 {
                Picker("Show first", selection: first) {
                    ForEach(preferences.values.compactOrder) { Text($0.title).tag($0) }
                }
            }
        } header: { Text("While closed") } footer: { SectionNote("Shown beside the camera when there is something to report.") }
    }

    private var first: Binding<ActivityID> {
        Binding {
            preferences.values.compactOrder.first ?? .timer
        } set: { choice in
            preferences.values.compactOrder = [choice] + preferences.values.compactOrder.filter { $0 != choice }
        }
    }

    private func membership(of activity: ActivityID, in list: WritableKeyPath<PreferenceValues, [ActivityID]>, limit: Int) -> Binding<Bool> {
        Binding {
            preferences.values[keyPath: list].contains(activity)
        } set: { included in
            var items = preferences.values[keyPath: list].filter { $0 != activity }
            if included, items.count < limit { items.append(activity) }
            preferences.values[keyPath: list] = items
        }
    }

    private func move(_ page: Page, by offset: Int) {
        guard let index = preferences.values.pages.firstIndex(of: page),
              preferences.values.pages.indices.contains(index + offset) else { return }
        preferences.values.pages.swapAt(index, index + offset)
    }
}

private struct ActivityPicker: View {
    let title: String
    @Binding var selection: ActivityID
    let excluding: ActivityID?

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(ActivityID.allCases.filter { $0 != excluding }) { Text($0.title).tag($0) }
        }
        .labelsHidden()
    }
}

/// Forms push footers to the trailing edge otherwise.
struct SectionNote: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AboutView: View {
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "development" }

    var body: some View {
        VStack(spacing: 10) {
            AppIcon().scaleEffect(0.11).frame(width: 112, height: 112)
            Text("jpy").font(.system(size: 28, weight: .bold, design: .rounded))
            Text("Version \(version)").foregroundStyle(.secondary)
            Text("Free and open source under the MIT license.").padding(.top, 4)
            Link("Source code", destination: URL(string: "https://github.com/DevSingularity/jpy")!)
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
