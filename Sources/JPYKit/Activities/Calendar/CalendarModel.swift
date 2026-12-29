import AppKit
import EventKit
import Observation

@MainActor @Observable
final class CalendarModel: ActivityModel {
    /// The event being typed. Kept here so closing the panel does not lose it.
    struct Draft: Equatable {
        var text = ""
        var isSaving = false
        var failure: String?
    }

    var access = CalendarAccess.notAsked
    var draft: Draft?
    /// nil until the first read finishes.
    private(set) var list: CalendarList?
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
    @ObservationIgnored private let reader: any EventReading
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var minute: Task<Void, Never>?

    init(preferences: Preferences, reader: any EventReading = EventReader()) {
        self.preferences = preferences
        self.reader = reader
    }

    var calendar: Calendar { .autoupdatingCurrent }
    var today: Date { calendar.startOfDay(for: now) }
    var hidesEverything: Bool {
        guard let list, !list.sources.isEmpty else { return false }
        return list.sources.allSatisfy { preferences.values.hiddenCalendars.contains($0.id) }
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

    /// The first timed event after an empty day, as far as events are loaded.
    func nextEvent(after day: Date) -> CalendarEvent? {
        guard let nearby else { return nil }
        return NextEvent.upcoming(in: shown(nearby.events), after: max(day, now))
    }

    private func shown(_ events: [CalendarEvent]) -> [CalendarEvent] {
        let hidden = preferences.values.hiddenCalendars
        return hidden.isEmpty ? events : events.filter { !hidden.contains($0.calendarID) }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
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

    func stop() {
        isRunning = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        minute?.cancel()
        minute = nil
        setVisible(false)
        soon = []
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        guard !isDemo else { return }
        if visible {
            if draft?.text.isEmpty != false {
                draft = nil
                selectedDay = calendar.startOfDay(for: Date())
            }
            refresh()
        } else {
            nearby = nil
        }
    }

    func select(_ day: Date) {
        selectedDay = calendar.startOfDay(for: day)
        guard !isDemo, isVisible else { return }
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

    // MARK: Adding

    var parsedDraft: NewEvent? {
        draft.flatMap { QuickAdd.parse($0.text, on: selectedDay, now: now, calendar: calendar) }
    }

    var destination: CalendarSource? { list?.destination(preferring: preferences.values.newEventCalendar) }

    func saveDraft() {
        guard let event = parsedDraft, draft?.isSaving == false else { return }
        guard !isDemo else { return draft = nil }
        draft?.isSaving = true
        draft?.failure = nil
        let destination = destination?.id
        Task {
            do {
                try await reader.add(event, to: destination)
                draft = nil
                select(event.start)
                load()
            } catch {
                draft?.isSaving = false
                draft?.failure = error.localizedDescription
            }
        }
    }

    // MARK: Refreshing

    func syncAccounts() {
        guard !isDemo else { return }
        Task {
            await reader.syncAccounts()
            refresh()
        }
    }

    func refresh() {
        guard !isDemo else { return }
        let wasOnToday = selectedDay == today
        now = Date()
        if wasOnToday || calendar.startOfDay(for: selectedDay) != selectedDay { selectedDay = today }
        access = reader.access
        guard access == .granted else {
            minute?.cancel()
            minute = nil
            (list, nearby, soon) = (nil, nil, [])
            return
        }
        requestFailed = false
        load()
        if isRunning, minute == nil { minute = Task { [weak self] in await self?.tickEveryMinute() } }
    }

    /// A read in progress always finishes, then runs again if anything changed meanwhile.
    /// Cancelling it instead would never show events while changes keep arriving.
    private func load() {
        guard access == .granted else { return }
        isStale = true
        guard loading == nil else { return }
        loading = Task { [weak self] in
            while self?.isStale == true { await self?.loadOnce() }
            self?.loading = nil
        }
    }

    private func loadOnce() async {
        isStale = false
        let around = isVisible ? span(from: selectedDay, before: 14, after: 15) : nil
        let next = isRunning ? span(from: today, before: 0, after: 2) : nil
        let list = await reader.calendars()
        let soon = if let next { await reader.events(in: next) } else { [CalendarEvent]() }
        let nearby = if let around { Window(interval: around, events: await reader.events(in: around)) } else { Window?.none }
        guard access == .granted else { return }
        self.list = list
        self.soon = isRunning ? soon : []
        self.nearby = isVisible ? nearby ?? self.nearby : nil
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
        func event(_ title: String, _ start: Date, _ end: Date, _ source: CalendarSource, allDay: Bool = false, call: String? = nil) -> CalendarEvent {
            CalendarEvent(item: title, title: title, start: start, end: end, isAllDay: allDay, calendarID: source.id, color: source.color,
                          meeting: MeetingLink.find(in: [call]))
        }
        let google = CalendarAccount(id: "google", kind: .google, title: "Google (maya@gmail.com)")
        let iCloud = CalendarAccount(id: "icloud", kind: .iCloud, title: "iCloud")
        let work = CalendarSource(id: "work", title: "Work", account: google, color: Theme.blue)
        let home = CalendarSource(id: "home", title: "Home", account: iCloud, color: Theme.green)
        let family = CalendarSource(id: "family", title: "Family", account: iCloud, color: Theme.yellow)
        let birthdays = CalendarSource(id: "birthdays", title: "Birthdays", account: CalendarAccount(id: "birthdays", kind: .birthdays, title: "Birthdays"),
                                       color: Theme.violet, isWritable: false)
        let events = [
            event("Leo's birthday", at(0), at(23, 59), birthdays, allDay: true),
            event("Team standup", at(9, 30), at(9, 45), work, call: "https://meet.google.com/abc-defg-hij"),
            event("Design review", at(10, 17), at(11), work, call: "https://meet.google.com/abc-defg-hij"),
            event("Lunch with Sam", at(12, 30), at(13, 30), home),
            event("Write release notes", at(15), at(16), work),
            event("Climbing", at(18, 30), at(20), home),
            event("Dentist", at(8, 30, plus: 1), at(9, 15, plus: 1), home),
            event("Planning", at(11, plus: 2), at(12, plus: 2), work),
            event("Dinner at Ana's", at(19, plus: 2), at(21, plus: 2), family),
            event("Farmers market", at(9, 30, plus: 4), at(11, plus: 4), home),
            event("Retro", at(16, plus: -1), at(17, plus: -1), work),
        ]
        now = at(10, 12)
        selectedDay = day
        list = CalendarList(sources: [birthdays, family, home, work], defaultID: "home")
        soon = events
        nearby = span(from: day, before: 14, after: 15).map { Window(interval: $0, events: events) }
    }
}
