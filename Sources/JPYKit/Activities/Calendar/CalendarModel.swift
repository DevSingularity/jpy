import AppKit
import EventKit
import Observation

@MainActor @Observable
final class CalendarModel: ActivityModel {
    var access = CalendarAccess.notAsked
    /// nil until the first read finishes.
    private(set) var sources: [CalendarSource]?
    private(set) var selectedDay = Calendar.current.startOfDay(for: Date())
    /// Refreshed on the minute.
    private(set) var now = Date()
    /// The system declined to show its prompt, so Settings is the only way left.
    private(set) var requestFailed = false

    /// Events around the selected day, kept only while something shows them.
    private var nearby: Window?
    /// Today and tomorrow, for the closed notch.
    private var soon: [CalendarEvent] = []

    private struct Window {
        var interval: DateInterval
        var events: [CalendarEvent]
    }

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let reader = EventReader()
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var minute: Task<Void, Never>?

    init(preferences: Preferences) { self.preferences = preferences }

    var calendar: Calendar { .autoupdatingCurrent }
    var today: Date { calendar.startOfDay(for: now) }
    var hidesEverything: Bool {
        guard let sources, !sources.isEmpty else { return false }
        return sources.allSatisfy { preferences.values.hiddenCalendars.contains($0.id) }
    }

    var compact: CompactItem? {
        guard access == .granted, let text = NextEvent.text(for: shown(soon), at: now) else { return nil }
        return CompactItem(activity: .calendar, symbol: ActivityID.calendar.symbol, tint: Theme.red, text: text)
    }

    /// nil while that day is still loading.
    func schedule(for day: Date) -> DaySchedule? {
        guard let nearby, nearby.interval.contains(day) else { return nil }
        return DaySchedule(day: day, events: shown(nearby.events), calendar: calendar)
    }

    private func shown(_ events: [CalendarEvent]) -> [CalendarEvent] {
        let hidden = preferences.values.hiddenCalendars
        return hidden.isEmpty ? events : events.filter { !hidden.contains($0.calendarID) }
    }

    func start() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [.EKEventStoreChanged, .NSCalendarDayChanged, .NSSystemClockDidChange,
                                          .NSSystemTimeZoneDidChange, NSApplication.didBecomeActiveNotification]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        guard !isDemo else { return }
        if visible {
            select(Date())
            refresh()
        } else {
            nearby = nil
        }
    }

    func select(_ day: Date) {
        selectedDay = calendar.startOfDay(for: day)
        guard !isDemo, access == .granted, isVisible else { return }
        let days = DayStrip.days(around: selectedDay, count: 7, calendar: calendar)
        if let nearby, days.allSatisfy(nearby.interval.contains) { return }
        load()
    }

    func move(by days: Int) {
        if let day = DayStrip.shift(selectedDay, by: days, calendar: calendar) { select(day) }
    }

    func requestAccess() {
        guard !isDemo else { return }
        Task {
            let before = access
            await reader.requestAccess()
            refresh()
            requestFailed = access == before
        }
    }

    // MARK: Refreshing

    func refresh() {
        guard !isDemo else { return }
        let wasOnToday = selectedDay == today
        now = Date()
        if wasOnToday || calendar.startOfDay(for: selectedDay) != selectedDay { selectedDay = today }
        access = EventReader.access
        guard access == .granted else {
            loading?.cancel()
            minute?.cancel()
            minute = nil
            (sources, nearby, soon) = (nil, nil, [])
            return
        }
        requestFailed = false
        load()
        if minute == nil { minute = Task { [weak self] in await self?.tickEveryMinute() } }
    }

    private func load() {
        loading?.cancel()
        let around = isVisible ? span(from: selectedDay, before: 14, after: 15) : nil
        let next = span(from: today, before: 0, after: 2)
        loading = Task { [weak self, reader] in
            let sources = await reader.calendars()
            guard !Task.isCancelled else { return }
            let soon = if let next { await reader.events(in: next) } else { [CalendarEvent]() }
            guard !Task.isCancelled else { return }
            let nearby = if let around { Window(interval: around, events: await reader.events(in: around)) } else { Window?.none }
            guard !Task.isCancelled, let self else { return }
            self.sources = sources
            self.soon = soon
            self.nearby = isVisible ? nearby : nil
        }
    }

    private func span(from day: Date, before: Int, after: Int) -> DateInterval? {
        guard let start = DayStrip.shift(day, by: -before, calendar: calendar),
              let end = DayStrip.shift(day, by: after, calendar: calendar) else { return nil }
        return DateInterval(start: start, end: end)
    }

    private func tickEveryMinute() async {
        while !Task.isCancelled {
            let past = Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
            try? await Task.sleep(for: .seconds(60 - past + 0.05), tolerance: .milliseconds(500))
            guard !Task.isCancelled else { return }
            // Move to the new day before `now` does, or the selection stays on yesterday.
            if calendar.isDateInToday(now) { now = Date() } else { refresh() }
        }
    }
}

// MARK: Demo

extension CalendarModel {
    func loadDemo() {
        isDemo = true
        access = .granted
        let day = calendar.date(from: DateComponents(year: 2026, month: 3, day: 11)) ?? now
        func at(_ hour: Int, _ minute: Int = 0, plus days: Int = 0) -> Date {
            let date = DayStrip.shift(day, by: days, calendar: calendar) ?? day
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
        }
        func event(_ title: String, _ start: Date, _ end: Date, _ source: CalendarSource, allDay: Bool = false) -> CalendarEvent {
            CalendarEvent(item: title, title: title, start: start, end: end, isAllDay: allDay, calendarID: source.id, color: source.color)
        }
        let work = CalendarSource(id: "work", title: "Work", account: "iCloud", color: Theme.blue)
        let home = CalendarSource(id: "home", title: "Home", account: "iCloud", color: Theme.green)
        let birthdays = CalendarSource(id: "birthdays", title: "Birthdays", account: "Other", color: Theme.violet)
        let events = [
            event("Maya's birthday", at(0), at(23, 59), birthdays, allDay: true),
            event("Team standup", at(9, 30), at(9, 45), work),
            event("Design review", at(10, 17), at(11), work),
            event("Lunch with Sam", at(12, 30), at(13, 30), home),
            event("Write release notes", at(15), at(16), work),
            event("Climbing", at(18, 30), at(20), home),
            event("Dentist", at(8, 30, plus: 1), at(9, 15, plus: 1), home),
            event("Planning", at(11, plus: 2), at(12, plus: 2), work),
            event("Retro", at(16, plus: -1), at(17, plus: -1), work),
        ]
        now = at(10, 12)
        selectedDay = day
        sources = [work, home, birthdays]
        soon = events
        nearby = span(from: day, before: 14, after: 15).map { Window(interval: $0, events: events) }
    }
}
