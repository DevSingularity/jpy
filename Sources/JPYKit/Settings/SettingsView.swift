import SwiftUI

struct SettingsView: View {
    let services: Services
    @Bindable var navigation: SettingsNavigation
    @State var query = ""

    var body: some View {
        NavigationSplitView {
            SettingsSidebar(services: services, navigation: navigation, query: $query)
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 280)
        } detail: {
            SettingsPage(services: services, navigation: navigation)
                .overlay { RowSpotlight(navigation: navigation) }
                .safeAreaInset(edge: .bottom, spacing: 0) { UndoBar(navigation: navigation, preferences: services.preferences) }
                .navigationTitle(navigation.section.title)
        }
    }
}

/// What the sidebar opens.
struct SettingsPage: View {
    let services: Services
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        page.environment(\.showsMoreSettings, $navigation.showsMore)
    }

    @ViewBuilder
    private var page: some View {
        let preferences = services.preferences
        switch navigation.section {
        case .general:
            Form {
                GeneralSettings(preferences: preferences)
                FeedbackSettings { services.openFeedback?(nil) }
                UpdateSettings(model: services.updates, preferences: preferences, isDemo: services.isDemo)
                DataSettings(services: services)
            }
            .formStyle(.grouped)
        case .appearance: AppearanceSettings(preferences: preferences, navigation: navigation)
        case .library: LibraryView(preferences: preferences, navigation: navigation)
        case .connections: Form { ConnectionsSettings(services: services) }.formStyle(.grouped)
        case .search: Form { QuickSettings(model: services.quick) }.formStyle(.grouped)
        case .shortcuts: Form { ShortcutsSettings(quick: services.quick, preferences: preferences) }.formStyle(.grouped)
        case .pages: PagesView(preferences: preferences, navigation: navigation)
        case .setups: SetupsView(preferences: preferences, navigation: navigation)
        case .alerts: Form { HUDSettings(monitor: services.hardware, preferences: preferences) }.formStyle(.grouped)
        case .about: AboutView()
        case .component(let activity): ComponentSettings(activity: activity, services: services, navigation: navigation).id(activity)
        }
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
