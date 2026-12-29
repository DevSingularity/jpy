import SwiftUI

/// Every component jpy has. Adding one puts it on a page.
struct LibraryView: View {
    @Bindable var preferences: Preferences
    let connections: Connections
    let open: (SettingsSection) -> Void
    @State private var search = ""

    private let columns = [GridItem(.adaptive(minimum: 230), spacing: 12)]

    private func matches(in category: ActivityID.Category) -> [ActivityID] {
        ActivityID.allCases.filter {
            $0.category == category && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.summary.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(ActivityID.Category.allCases) { category in
                    let activities = matches(in: category)
                    if !activities.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(category.rawValue).font(.headline)
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(activities) { card($0) }
                            }
                        }
                    }
                }
                if ActivityID.Category.allCases.allSatisfy({ matches(in: $0).isEmpty }) {
                    ContentUnavailableView.search(text: search).frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
        .searchable(text: $search, prompt: "Search components")
    }

    private func card(_ activity: ActivityID) -> some View {
        let isAdded = preferences.values.isOnPage(activity)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: activity.symbol)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(activity.tint)
                    .frame(width: 32, height: 32)
                    .background(.black, in: .rect(cornerRadius: 9, style: .continuous))
                Text(activity.title).font(.headline)
                Spacer(minLength: 0)
                if isAdded {
                    Button("Remove") { preferences.values.remove(activity) }
                        .accessibilityLabel("Remove \(activity.title)")
                } else {
                    Button("Add") { preferences.values.add(activity) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!preferences.values.hasRoom)
                        .help(preferences.values.hasRoom ? "" : "All pages are full. Remove something first.")
                        .accessibilityLabel("Add \(activity.title)")
                }
            }
            Text(activity.summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline) {
                if !activity.connectors.isEmpty {
                    Button { open(.connections) } label: {
                        Text("Works with \(activity.connectors.map(\.title).formatted(.list(type: .and)))")
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Button("Customize") { open(.component(activity)) }
                    .fixedSize()
                    .accessibilityLabel("Customize \(activity.title)")
            }
            .font(.caption)
            .buttonStyle(.link)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14, style: .continuous))
    }
}
