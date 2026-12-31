import AppKit
import SwiftUI

/// Finished rounds as events. macOS is asked only once somebody switches this on.
struct RoundCalendarSettings: View {
    let keeper: RoundKeeper
    @Binding var options: TimerOptions

    var body: some View {
        Section {
            Toggle(isOn: keepsRounds) {
                Text("Keep rounds in your calendar")
                Text("A finished round becomes an event with its name, marked as free. If you share the calendar, others see it.")
            }
            if options.keepsRounds { place }
        } footer: {
            if options.keepsRounds, let note { SectionNote("\(note)") }
        }
        .task(id: options.keepsRounds) { if options.keepsRounds { await keeper.refresh() } }
        // Back from System Settings, where the answer can have changed.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if options.keepsRounds { Task { await keeper.refresh() } }
        }
    }

    private var keepsRounds: Binding<Bool> {
        Binding { options.keepsRounds } set: { isOn in
            options.keepsRounds = isOn
            if isOn { Task { await keeper.allowAdding() } }
        }
    }

    @ViewBuilder
    private var place: some View {
        switch keeper.access {
        case nil: LabeledContent("Calendar", value: "Loading calendars")
        case .granted: if let list = keeper.list { picker(list) }
        case .writeOnly:
            LabeledContent("Calendar") {
                HStack {
                    Text(options.roundCalendar == nil ? "Your default one" : "Not found").foregroundStyle(.secondary)
                    if options.roundCalendar != nil { Button("Use the default one") { options.roundCalendar = nil } }
                    ask("Choose another") { await keeper.allowChoosing() }
                }
            }
        case .notAsked, .denied, .restricted:
            LabeledContent("Calendar access") {
                HStack {
                    Text(keeper.access == .restricted ? "Restricted" : "Off").foregroundStyle(.secondary)
                    if keeper.access == .notAsked { ask("Allow adding events") { await keeper.allowAdding() } } else { systemSettings }
                }
            }
        }
    }

    @ViewBuilder
    private func ask(_ title: String, _ question: @escaping () async -> Void) -> some View {
        if keeper.requestFailed { systemSettings } else { Button(title) { Task { await question() } } }
    }

    private var systemSettings: some View { Button("Open System Settings", action: CalendarLinks.openPrivacySettings) }

    private func picker(_ list: CalendarList) -> some View {
        Picker("Calendar", selection: $options.roundCalendar) {
            Text(list.defaultSource.map { "System default (\($0.title))" } ?? "System default").tag(String?.none)
            if let id = options.roundCalendar, !list.sources.contains(where: { $0.id == id && $0.isWritable }) { Text("Not found").tag(Optional(id)) }
            ForEach(list.accounts, id: \.self) { account in
                let writable = list.sources(in: account).filter(\.isWritable)
                if !writable.isEmpty { Section(account.title) { ForEach(writable) { Text($0.title).tag(Optional($0.id)) } } }
            }
        }
    }

    private var note: String? {
        if let failure = keeper.failure { return "The last round counted, but it is \(failure == .unsure ? "maybe " : "")not in your calendar. \(failure.reason)" }
        return switch keeper.access {
        case .writeOnly: "jpy may only add events, so macOS puts them in your default calendar. To choose another one, macOS asks for full access."
        case .notAsked, .denied, .restricted: "Until jpy may add events, rounds count as always and nothing is written."
        case nil, .granted: nil
        }
    }
}
