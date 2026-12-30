import AppKit

@MainActor
enum CalendarLinks {
    static func openPrivacySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
    }

    static func join(_ meeting: MeetingLink, in browser: String?) {
        let steps = CallBrowser.steps(for: browser, among: browser == nil ? [] : CallBrowser.installed())
        Task {
            for step in steps where await open(meeting.url, step) { return }
        }
    }

    private static func open(_ url: URL, _ step: CallBrowser.Step) async -> Bool {
        let workspace = NSWorkspace.shared, configuration = NSWorkspace.OpenConfiguration()
        // Another step follows a failed one, so there is nothing to tell.
        configuration.promptsUserIfNeeded = false
        switch step {
        case .ownApp:
            configuration.requiresUniversalLinks = true
            return (try? await workspace.open(url, configuration: configuration)) != nil
        case .browser(let app):
            return (try? await workspace.open([url], withApplicationAt: app, configuration: configuration)) != nil
        case .usual:
            return workspace.open(url)
        }
    }

    static func openCalendar() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }

    static func open(_ event: CalendarEvent) {
        guard let url = url(for: event), NSWorkspace.shared.open(url) else { return openCalendar() }
    }

    static func openMap(of place: String) {
        if let name = place.addingPercentEncoding(withAllowedCharacters: .alphanumerics) { open("maps://?q=\(name)") }
    }

    /// Calendar's own link format. Repeating events need the start in UTC to pick the right occurrence.
    nonisolated static func url(for event: CalendarEvent) -> URL? {
        guard let item = event.item.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-"))) else { return nil }
        let style = Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted, timeZone: .gmt)
        let occurrence = event.isRepeating ? "\(event.start.formatted(style))/" : ""
        return URL(string: "ical://ekevent/\(occurrence)\(item)?method=show&options=more")
    }

    private static func open(_ link: String) {
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }
}
