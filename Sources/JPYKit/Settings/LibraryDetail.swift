import SwiftUI

/// A larger look at one component before it is added: every size, what it needs and what can be changed.
struct LibraryDetail: View {
    let activity: ActivityID
    let preferences: Preferences
    let navigation: SettingsNavigation
    let tryOut: (ActivityID) -> Void
    let back: () -> Void

    private var appearance: AppearanceOptions { preferences.values.appearanceOptions }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button(action: back) { Label("Library", systemImage: "chevron.left") }.buttonStyle(.link).keyboardShortcut(.cancelAction).accessibilityLabel("Library")
                ComponentTitle(activity: activity, preferences: preferences, font: .title2.weight(.semibold))
                VStack(alignment: .leading, spacing: 6) {
                    Text(activity.summary)
                    NeedLabel(need: activity.need)
                }
                LibraryButtons(activity: activity, preferences: preferences, navigation: navigation, tryOut: tryOut)
                pictures
                if !options.isEmpty { fact("You can change", options) }
                if !activity.connectors.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        fact("Works with", activity.connectors.map(\.title).spokenList(.and))
                        Button("Open Connections") { navigation.section = .connections }
                    }
                }
            }
            .padding(20)
        }
    }

    private var pictures: some View {
        VStack(spacing: 14) {
            ClosedLook(activity: activity, appearance: appearance)
            caption(ActivityID.closedChoices.contains(activity) ? "While closed" : "Nothing while closed")
            // About as small as the whole page below it.
            OpenLook(activity: activity, size: .half, appearance: appearance).frame(maxWidth: Theme.halfWidth * 0.82)
            caption("Half a page")
            OpenLook(activity: activity, size: .full, appearance: appearance).frame(maxWidth: Theme.fullWidth)
            caption("Whole page")
        }
        .padding([.horizontal, .bottom], 14)
        .frame(maxWidth: .infinity)
        .background(.quaternary, in: .rect(cornerRadius: 14, style: .continuous))
        .appearance(appearance, hasCamera: true)
    }

    private func caption(_ text: String) -> some View { Text(text).font(.caption).fontDesign(.default).foregroundStyle(.secondary).padding(.top, -8) }

    /// The first few, by their names in Settings.
    private var options: String {
        let rows = SettingsIndex.rows.filter { $0.section == .component(activity) }.map(\.title), rest = rows.count - 6
        return (rest > 1 ? rows.prefix(6) + ["\(rest) more"] : rows).spokenList(.and)
    }

    private func fact(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension [String] {
    /// jpy speaks English, whatever language the Mac is in.
    func spokenList(_ type: ListFormatStyle<StringStyle, [String]>.ListType) -> String { formatted(.list(type: type).locale(Locale(identifier: "en_GB"))) }
}
