import SwiftUI

/// Every component jpy has, with a picture of each. Adding one puts it on a page.
struct LibraryView: View {
    let preferences: Preferences
    let navigation: SettingsNavigation

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: 14, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(ActivityID.Category.allCases) { category in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(category.rawValue).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                            ForEach(ActivityID.library.filter { $0.category == category }) { card($0) }
                        }
                    }
                }
                SectionNote("The pictures use sample data.")
            }
            .padding(20)
        }
    }

    private func card(_ activity: ActivityID) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ComponentPicture(activity: activity, appearance: preferences.values.appearanceOptions).padding(8).frame(maxWidth: .infinity).background(Theme.ink).appearance(preferences.values.appearanceOptions, hasCamera: false)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SettingsIcon(.component(activity), size: 22)
                    Text(activity.title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    membership(activity).fixedSize()
                }
                Text(activity.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                links(activity)
            }
            .padding(12)
            .frame(minHeight: 112, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.5))
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func membership(_ activity: ActivityID) -> some View {
        let values = preferences.values
        if values.inUse.contains(activity) {
            Button("Remove") { change("\(activity.title) is removed.") { $0.remove(activity) } }.accessibilityLabel("Remove \(activity.title)")
        } else {
            Button("Add") { change("\(activity.title) is on a page.") { $0.add(activity) } }
                .buttonStyle(.borderedProminent)
                .disabled(!values.hasRoom)
                .help(values.hasRoom ? "" : "All pages are full. Remove something first.")
                .accessibilityLabel("Add \(activity.title)")
        }
    }

    private func links(_ activity: ActivityID) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if !activity.connectors.isEmpty {
                let services = "Works with \(activity.connectors.map(\.title).formatted(.list(type: .and)))"
                Button("Connect") { navigation.section = .connections }.fixedSize().help(services).accessibilityLabel(services)
            }
            Spacer(minLength: 0)
            Button("Customize") { navigation.section = .component(activity) }.fixedSize().accessibilityLabel("Customize \(activity.title)")
        }
        .font(.callout)
        .buttonStyle(.link)
    }

    private func change(_ message: String, _ body: (inout PreferenceValues) -> Void) {
        navigation.perform(message, on: preferences, touching: SetupFile.arrangement.contains, body)
    }
}
