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
                    accessAction
                }
            }
        } footer: {
            SectionNote("jpy reads and adds events through macOS and never sends them anywhere itself.")
        }
        .onAppear(perform: model.refresh)
        if model.access == .granted, let list = model.list {
            newEvents(list)
            if list.sources.isEmpty {
                Section("Calendars") { Text("No calendars yet. Add one in Calendar.").foregroundStyle(.secondary) }
            }
            ForEach(list.accounts, id: \.self) { account in
                Section(account.title) {
                    ForEach(list.sources(in: account)) { source in
                        Toggle(isOn: isShown(source)) { CalendarName(source: source) }
                    }
                }
            }
        }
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
    private var accessAction: some View {
        switch model.access {
        case .notAsked where !model.requestFailed, .writeOnly where !model.requestFailed:
            Button("Allow full access", action: model.requestAccess)
        case .granted: EmptyView()
        default: Button("Open privacy settings", action: CalendarLinks.openPrivacySettings)
        }
    }

    private func newEvents(_ list: CalendarList) -> some View {
        Section {
            Picker("Add new events to", selection: $preferences.values.newEventCalendar) {
                Text(list.defaultSource.map { "System default (\($0.title))" } ?? "System default").tag(String?.none)
                ForEach(list.accounts, id: \.self) { account in
                    let writable = list.sources(in: account).filter(\.isWritable)
                    if !writable.isEmpty {
                        Section(account.title) {
                            ForEach(writable) { Text($0.title).tag(Optional($0.id)) }
                        }
                    }
                }
            }
            LabeledContent("Sync accounts") { Button("Refresh now", action: model.syncAccounts) }
        } footer: {
            SectionNote("Events you add sync to the account that owns the calendar, Google included. macOS decides how fast changes from Google arrive. Refresh asks it to check now, but they can still take a while.")
                .multilineTextAlignment(.leading)
        }
    }

    private func isShown(_ source: CalendarSource) -> Binding<Bool> {
        Binding {
            !preferences.values.hiddenCalendars.contains(source.id)
        } set: { shown in
            if shown { preferences.values.hiddenCalendars.remove(source.id) } else { preferences.values.hiddenCalendars.insert(source.id) }
        }
    }
}

private struct CalendarName: View {
    let source: CalendarSource

    var body: some View {
        HStack {
            Circle().fill(source.color).frame(width: 10, height: 10)
            Text(source.title)
        }
    }
}
