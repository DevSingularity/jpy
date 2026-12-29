import ServiceManagement
import SwiftUI

enum SettingsSection: Hashable, Identifiable {
    case general, library, pages, connections, search, alerts, about
    case component(ActivityID)

    static let main: [SettingsSection] = [.general, .library, .pages, .connections, .search, .alerts, .about]

    var id: Self { self }
    var title: String {
        switch self {
        case .general: "General"
        case .library: "Library"
        case .pages: "Pages"
        case .connections: "Connections"
        case .search: "Search"
        case .alerts: "Alerts"
        case .about: "About"
        case .component(let activity): activity.title
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .library: "square.grid.2x2"
        case .pages: "rectangle.split.2x1"
        case .connections: "link"
        case .search: "magnifyingglass"
        case .alerts: "speaker.wave.2"
        case .about: "info.circle"
        case .component(let activity): activity.symbol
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
            List(selection: selection) {
                ForEach(SettingsSection.main, content: row)
                Section("Your components") {
                    ForEach(components.map(SettingsSection.component), content: row)
                }
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            detail.navigationTitle(navigation.section.title)
        }
    }

    /// Components in use, plus the one being looked at from the library.
    private var components: [ActivityID] {
        let running = services.preferences.values.running
        return ActivityID.allCases.filter { running.contains($0) || navigation.section == .component($0) }
    }

    private func row(_ item: SettingsSection) -> some View {
        Label(item.title, systemImage: item.symbol).tag(item)
    }

    @ViewBuilder
    private var detail: some View {
        switch navigation.section {
        case .general:
            Form {
                GeneralSettings(preferences: services.preferences)
                UpdateSettings(model: services.updates, preferences: services.preferences, isDemo: services.isDemo)
                DataSettings(services: services)
            }
            .formStyle(.grouped)
        case .library: LibraryView(preferences: services.preferences, connections: services.connections) { navigation.section = $0 }
        case .connections: Form { ConnectionsSettings(connections: services.connections) }.formStyle(.grouped)
        case .search: Form { QuickSettings(model: services.quick, preferences: services.preferences) }.formStyle(.grouped)
        case .pages: Form { PagesSettings(preferences: services.preferences) }.formStyle(.grouped)
        case .alerts: Form { HUDSettings(monitor: services.hardware, preferences: services.preferences) }.formStyle(.grouped)
        case .about: AboutView()
        case .component(let activity): ComponentSettings(activity: activity, services: services).id(activity)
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
                Text("Every display").tag(DisplayChoice.every)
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
            ForEach(preferences.values.compactOrder) { activity in
                HStack {
                    Label(activity.title, systemImage: activity.symbol)
                    Spacer()
                    Button("Show \(activity.title) earlier", systemImage: "chevron.up") { moveClosed(activity, by: -1) }
                        .labelStyle(.iconOnly)
                        .disabled(activity == preferences.values.compactOrder.first)
                    Button("Show \(activity.title) later", systemImage: "chevron.down") { moveClosed(activity, by: 1) }
                        .labelStyle(.iconOnly)
                        .disabled(activity == preferences.values.compactOrder.last)
                    Button("Hide \(activity.title) while closed", systemImage: "minus.circle") {
                        preferences.values.setShowsWhileClosed(activity, false)
                    }
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }
            Menu("Add") {
                ForEach(ActivityID.closedChoices.filter { !preferences.values.showsWhileClosed($0) }) { activity in
                    Button(activity.title, systemImage: activity.symbol) { preferences.values.setShowsWhileClosed(activity, true) }
                }
            }
            .fixedSize()
            .disabled(preferences.values.compactOrder.count >= PreferenceValues.closedLimit)
            Toggle(isOn: $preferences.values.keepsRightSideFree) {
                Text("Leave room for menu bar icons")
                Text("Shows only the first one, left of the camera.")
            }
        } header: { Text("While closed") } footer: {
            SectionNote("Up to three. The first sits beside the camera and the next in the bubble. A running timer, a coming event or keep awake goes first while it lasts.")
        }
    }

    private func moveClosed(_ activity: ActivityID, by offset: Int) {
        guard let index = preferences.values.compactOrder.firstIndex(of: activity),
              preferences.values.compactOrder.indices.contains(index + offset) else { return }
        preferences.values.compactOrder.swapAt(index, index + offset)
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
