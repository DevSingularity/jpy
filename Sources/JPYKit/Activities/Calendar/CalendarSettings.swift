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
        closed
        tile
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

    private var options: Binding<CalendarOptions> { $preferences.values.calendarOptions }

    private var closed: some View {
        Section {
            Picker("Beside the camera", selection: options.closedText) {
                ForEach(CalendarOptions.ClosedText.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Picker("Appears", selection: options.notice) {
                ForEach(CalendarOptions.notices, id: \.self) { Text($0 == 60 ? "1 hour before" : "\($0) minutes before").tag($0) }
            }
            Toggle(isOn: options.announcesCalls) {
                Text("Widen for calls")
                Text("Shows the title and a Join button from one minute before a call until you join, for up to ten minutes.")
            }
            Toggle("Only in working hours", isOn: options.keepsWorkingHours)
            if options.wrappedValue.keepsWorkingHours {
                Picker("From", selection: options.workStart) { hours(0..<options.wrappedValue.workEnd) }
                Picker("Until", selection: options.workEnd) { hours(options.wrappedValue.workStart + 1..<25) }
            }
        } header: { Text("While closed") } footer: {
            if !preferences.values.showsWhileClosed(.calendar) {
                SectionNote("Turn on While closed above to use these.")
            } else if options.wrappedValue.keepsWorkingHours {
                SectionNote("Weekends stay quiet too. The tile still shows the whole day.")
            }
        }
    }

    private var tile: some View {
        Section("On the tile") {
            Picker("Day strip", selection: options.strip) {
                ForEach(CalendarOptions.Strip.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Picker("List", selection: options.daysAhead) {
                ForEach(CalendarOptions.reaches, id: \.self) { Text(reach($0)).tag($0) }
            }
            Toggle("All-day events", isOn: options.showsAllDay)
            Toggle(isOn: options.showsDeclined) {
                Text("Declined events")
                Text("Crossed out, and never announced.")
            }
        }
    }

    private func reach(_ days: Int) -> String {
        switch days {
        case 0: "The chosen day"
        case 1: "And the day after"
        default: "And \(days) days after"
        }
    }

    private func hours(_ range: Range<Int>) -> some View {
        ForEach(range, id: \.self) { Text(Self.name(ofHour: $0)).tag($0) }
    }

    private static func name(ofHour hour: Int) -> String {
        if hour == 24 { return "Midnight" }
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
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
