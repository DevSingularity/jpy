import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct CalendarSettings: View {
    let model: CalendarModel
    @Bindable var preferences: Preferences
    @State private var browsers: [CallBrowser] = []

    private var hasAccess: Bool { model.access == .granted }

    var body: some View {
        if !hasAccess { access }
        closed.task { await model.watchAccounts() }
        alert
        tile
        Section {
            calls
            if hasAccess, let list = model.list { destination(list) }
        }
        if hasAccess, let list = model.list {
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
        MoreSettings {
            quiet
            Section {
                Toggle(isOn: options.showsDeclined) {
                    Text("Declined events")
                    Text("Crossed out, and never announced.")
                }
            }
            if hasAccess {
                access
                Section {
                    LabeledContent("Sync accounts") { Button("Refresh now", action: model.syncAccounts) }
                } footer: {
                    SectionNote("New events sync to their calendar's account. Google changes can arrive late, even after a refresh.")
                }
            }
        }
    }

    private var access: some View {
        Section {
            LabeledContent("Calendar access") {
                HStack {
                    Text(status).foregroundStyle(.secondary)
                    accessAction
                }
            }
        } footer: {
            SectionNote("Events go through macOS. jpy sends them nowhere.")
        }
    }

    private var options: Binding<CalendarOptions> { $preferences.values.calendarOptions }

    private var closed: some View {
        Section("While closed") {
            Picker("What shows while closed", selection: options.closedText) {
                ForEach(CalendarOptions.ClosedText.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Picker("Event appears", selection: options.notice) {
                ForEach(CalendarOptions.notices, id: \.self) { Text($0 == 60 ? "1 hour before" : "\($0) minutes before").tag($0) }
            }
        }
        .disabled(!preferences.values.showsWhileClosed(.calendar))
    }

    private var alert: some View {
        Section {
            Picker(selection: options.alert) {
                ForEach(CalendarOptions.Alert.allCases, id: \.self) { Text($0.name).tag($0) }
            } label: {
                Text("Alert on every display")
                Text("A large card with the title and Join. It stays away while the screen is shared, recorded or mirrored.")
            }
            if options.wrappedValue.alert != .off {
                Picker("Alert for", selection: options.alertsFor) {
                    ForEach(CalendarOptions.AlertsFor.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            }
        } footer: {
            if options.wrappedValue.alert != .off, !preferences.values.running.contains(.calendar) {
                SectionNote("It works once Calendar is on a page, in the header or shown while closed.")
            } else if options.wrappedValue.alert != .off {
                SectionNote("While another app keeps the display on, as calls, slides and films do, the card leaves out the title.")
            }
        }
    }

    private var showsWhileClosed: Bool { preferences.values.showsWhileClosed(.calendar) }

    @ViewBuilder
    private var quiet: some View {
        Section {
            Toggle(isOn: options.showsTimeLeft) {
                Text("Time left while an event runs")
                Text("Beside the camera, with a short note five minutes before the end.")
            }
            Toggle(isOn: options.announcesCalls) {
                Text("Show Join before calls")
                Text("With the title, from a minute before until you join, for ten minutes at most.")
            }
            Toggle(isOn: options.offersMirror) {
                Text("Offer Mirror before calls")
                Text("Three minutes before, while Mirror is in jpy and no other app uses the camera.")
            }
        }
        .disabled(!showsWhileClosed)
        Section {
            Toggle(isOn: options.keepsWorkingHours) {
                Text("Only in working hours")
                Text("Not at weekends either. The tile still shows everything.")
            }
            if options.wrappedValue.keepsWorkingHours {
                Picker("From", selection: options.workStart) { hours(0..<options.wrappedValue.workEnd) }
                Picker("Until", selection: options.workEnd) { hours(options.wrappedValue.workStart + 1..<25) }
            }
        }
        .disabled(!showsWhileClosed && options.wrappedValue.alert == .off)
    }

    private var tile: some View {
        Section("On the tile") {
            Picker("Day strip", selection: options.strip) {
                ForEach(CalendarOptions.Strip.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Picker("Show events of", selection: options.daysAhead) {
                ForEach(CalendarOptions.reaches, id: \.self) { Text(reach($0)).tag($0) }
            }
            Toggle("All-day events", isOn: options.showsAllDay)
        }
    }

    private var calls: some View {
        Picker("Open calls in", selection: callBrowser) {
            Text("Your usual browser").tag(String?.none)
            Divider()
            ForEach(browsers) { Text($0.name).tag(Optional($0.id)) }
        }
        .onAppear { browsers = model.browsers }
    }

    /// A chosen browser that is gone shows as the usual one, because that is where calls open then.
    private var callBrowser: Binding<String?> {
        Binding {
            browsers.first { $0.id == options.wrappedValue.callBrowser }?.id
        } set: { options.wrappedValue.callBrowser = $0 }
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
        case nil: "Loading"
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
        case nil, .granted: EmptyView()
        default: Button("Open System Settings", action: CalendarLinks.openPrivacySettings)
        }
    }

    private func destination(_ list: CalendarList) -> some View {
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
