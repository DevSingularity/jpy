import SwiftUI

/// Every component jpy has. People find one, look at it, try it, and add it.
struct LibraryView: View {
    let preferences: Preferences
    let navigation: SettingsNavigation
    /// Opens it in a window of its own. No page changes.
    let tryOut: (ActivityID) -> Void
    @State var query = ""
    /// The one with the larger look.
    @State var shown: ActivityID?
    @State private var category: ActivityID.Category?

    private static let columns = [GridItem(.adaptive(minimum: 220), spacing: 14, alignment: .top)]

    var body: some View {
        ZStack {
            // Stays underneath, so going back leads to the same place in the list.
            list.opacity(shown == nil ? 1 : 0).disabled(shown != nil).accessibilityHidden(shown != nil)
            if let shown {
                LibraryDetail(activity: shown, preferences: preferences, navigation: navigation, tryOut: tryOut) { self.shown = nil }
            }
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if isFinding { cards(found) } else {
                    SectionNote("The pictures use sample data. **Try** opens a component in a window with your own, and your pages stay as they are.")
                    ForEach(ActivityID.Category.allCases.filter { category == nil || $0 == category }) { category in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(category.rawValue).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                            cards(LibrarySearch.found("", for: category))
                        }
                    }
                }
                MakeYourOwn(isInPlace: found.isEmpty, navigation: navigation)
            }
            .padding(20)
        }
        .safeAreaInset(edge: .top, spacing: 0) { finder }
    }

    private var found: [ActivityID] { LibrarySearch.found(query, for: category) }

    private var isFinding: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var finder: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchBox(query: $query) { TextField("Find a component, such as pomodoro", text: $query).accessibilityLabel("Find a component") }
            HStack {
                Picker("Show components for", selection: $category) {
                    Text("All").tag(ActivityID.Category?.none)
                    ForEach(ActivityID.Category.allCases) { Text($0.rawValue).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
    }

    private func cards(_ activities: [ActivityID]) -> some View {
        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 14) {
            ForEach(activities) { activity in
                LibraryCard(activity: activity, preferences: preferences, navigation: navigation, tryOut: tryOut) { shown = activity }
            }
        }
    }
}

private struct LibraryCard: View {
    let activity: ActivityID
    let preferences: Preferences
    let navigation: SettingsNavigation
    let tryOut: (ActivityID) -> Void
    let look: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: look) { picture.contentShape(.rect) }
                .buttonStyle(.plain)
                .help("More about \(activity.title)")
                .accessibilityLabel("More about \(activity.title)")
            VStack(alignment: .leading, spacing: 8) {
                ComponentTitle(activity: activity, preferences: preferences)
                Text(activity.summary).font(.callout).fixedSize(horizontal: false, vertical: true)
                NeedLabel(need: activity.need)
                Spacer(minLength: 2)
                LibraryButtons(activity: activity, preferences: preferences, navigation: navigation, tryOut: tryOut)
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.5))
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    /// Closed above, open below, as on the display.
    private var picture: some View {
        let look = preferences.values.appearanceOptions
        return VStack(spacing: 8) {
            // Fits the narrowest card.
            ClosedLook(activity: activity, appearance: look, maxWidth: 206, maxScale: 0.8).frame(height: 26, alignment: .top)
            OpenLook(activity: activity, size: .half, appearance: look).padding([.horizontal, .bottom], 10)
        }
        .frame(maxWidth: .infinity)
        .background(.quaternary)
        .appearance(look, hasCamera: true)
    }
}

/// The tile on a piece of the notch it opens in.
struct OpenLook: View {
    let activity: ActivityID
    let size: ActivitySize
    let appearance: AppearanceOptions

    var body: some View {
        ComponentPicture(activity: activity, size: size, appearance: appearance)
            .padding(6)
            .background(Theme.ink, in: .rect(cornerRadius: 20, style: .continuous))
            .appearance(appearance, hasCamera: false)
    }
}

/// Its name, and where it is in use.
struct ComponentTitle: View {
    let activity: ActivityID
    let preferences: Preferences
    var font = Font.headline

    var body: some View {
        HStack(spacing: 8) {
            SettingsIcon(.component(activity), size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(activity.title).font(font).lineLimit(1).accessibilityAddTraits(.isHeader)
                if let places = preferences.values.whereabouts(of: activity) {
                    Label(places, systemImage: "checkmark").labelStyle(TightLabel()).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85).help(places)
                        .accessibilityLabel("In use. \(places)")
                }
            }
        }
        .frame(minHeight: 32)
    }
}

/// What it needs before it works, and when macOS asks for that.
struct NeedLabel: View {
    let need: ComponentNeed?

    var body: some View {
        Label([need?.text ?? "Works right away.", need?.question].compactMap { $0 }.joined(separator: " "),
              systemImage: need == nil ? "checkmark.circle" : need?.question == nil ? "info.circle" : "hand.raised")
            .labelStyle(TightLabel())
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            configuration.icon.accessibilityHidden(true)
            configuration.title
        }
    }
}

struct LibraryButtons: View {
    let activity: ActivityID
    let preferences: Preferences
    let navigation: SettingsNavigation
    let tryOut: (ActivityID) -> Void

    var body: some View {
        let values = preferences.values
        HStack(spacing: 8) {
            Button("Try") { tryOut(activity) }.help("Open \(activity.title) in a window").accessibilityLabel("Try \(activity.title)")
            if values.inUse.contains(activity) {
                Button("Remove") { change("\(activity.title) is removed.") { $0.remove(activity) } }.accessibilityLabel("Remove \(activity.title)")
            } else {
                Button("Add") { change("\(activity.title) is on a page.") { $0.add(activity) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!values.hasRoom)
                    .help(values.hasRoom ? "" : "All pages are full. Remove something first.")
                    .accessibilityLabel("Add \(activity.title)")
            }
            Spacer(minLength: 0)
            Button("Customize") { navigation.section = .component(activity) }.buttonStyle(.link).font(.callout).fixedSize().accessibilityLabel("Customize \(activity.title)")
        }
    }

    private func change(_ message: String, _ body: (inout PreferenceValues) -> Void) {
        navigation.perform(message, on: preferences, touching: SetupFile.arrangement.contains, body)
    }
}

/// For what no component does. It leads to the examples of Script.
private struct MakeYourOwn: View {
    /// Nothing was found, so this is the answer.
    let isInPlace: Bool
    let navigation: SettingsNavigation

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(isInPlace ? "Nothing here does that yet" : "Anything else").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            HStack(alignment: .center, spacing: 14) {
                SettingsIcon(.component(.script), size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Make your own").font(.headline)
                    Text("Script shows what any command prints: a number, a gauge or rows with links. Start from \(ScriptCommand.examples.map(\.title).formatted(.list(type: .or))).")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Link("How to write a card", destination: URL(string: "https://github.com/DevSingularity/jpy/blob/main/docs/COMPONENTS.md#cards")!).font(.callout)
                }
                Spacer(minLength: 0)
                Button("Choose an example", action: open).accessibilityLabel("Make your own")
            }
            .padding(14)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14, style: .continuous))
        }
    }

    /// Straight to the menu with the examples.
    private func open() {
        if let row = SettingsIndex.rows.first(where: { $0.section == .component(.script) && $0.row == "Add command" }) { navigation.open(row) }
    }
}
