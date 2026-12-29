import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct CalendarSettings: View {
    let model: CalendarModel
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            LabeledContent("Calendar access") {
                HStack {
                    Text(status).foregroundStyle(.secondary)
                    action
                }
            }
        } footer: {
            Text("jpy reads events to show them in the notch. They stay on this Mac.")
        }
        .onAppear(perform: model.refresh)
        if model.access == .granted { calendars }
    }

    private var status: String {
        switch model.access {
        case .notAsked: "Not set up"
        case .denied: "Off"
        case .restricted: "Restricted"
        case .writeOnly: "Add events only"
        case .granted: "On"
        }
    }

    @ViewBuilder
    private var action: some View {
        switch model.access {
        case .notAsked where !model.requestFailed, .writeOnly where !model.requestFailed:
            Button("Allow full access", action: model.requestAccess)
        case .granted: EmptyView()
        default: Button("Open privacy settings", action: CalendarLinks.openPrivacySettings)
        }
    }

    @ViewBuilder
    private var calendars: some View {
        if let sources = model.sources {
            if sources.isEmpty {
                Section("Calendars") { Text("No calendars yet. Add one in Calendar.").foregroundStyle(.secondary) }
            }
            ForEach(accounts(in: sources), id: \.self) { account in
                Section(account) {
                    ForEach(sources.filter { $0.account == account }) { source in
                        Toggle(isOn: isShown(source)) {
                            HStack {
                                Circle().fill(source.color).frame(width: 10, height: 10)
                                Text(source.title)
                            }
                        }
                    }
                }
            }
        }
    }

    private func accounts(in sources: [CalendarSource]) -> [String] {
        Array(Set(sources.map(\.account))).sorted()
    }

    private func isShown(_ source: CalendarSource) -> Binding<Bool> {
        Binding {
            !preferences.values.hiddenCalendars.contains(source.id)
        } set: { shown in
            if shown { preferences.values.hiddenCalendars.remove(source.id) } else { preferences.values.hiddenCalendars.insert(source.id) }
        }
    }
}
