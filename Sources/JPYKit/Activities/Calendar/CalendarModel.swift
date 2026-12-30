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

    /// nil until macOS has answered once.
    private(set) var access: CalendarAccess?
    /// The event whose place, people and notes are shown.
    private var openedID: CalendarEvent.ID?
    /// The month to pick a day from, while it is shown.
    private(set) var month: Date?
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
    /// When the last call joined on time starts. Nothing up to then is worth announcing any more.
    private var joined = Date.distantPast
    private var joinedID: CalendarEvent.ID?
    /// Events somebody does not want to hear about any more. Until jpy quits, by then they are over.
    private var skipped: Set<CalendarEvent.ID> = []
    /// Opens the note with this heading, or starts it. Services sets it.
    @ObservationIgnored var writeNote: (_ heading: String, _ known: [String]) -> Void = { _, _ in }

    private struct Window {
        var interval: DateInterval
        var events: [CalendarEvent]
    }

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let reader: any EventReading
    @ObservationIgnored private let openCall: @MainActor (MeetingLink, _ browser: String?) -> Void
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isVisible = false
    /// Settings pages that show the calendars.
    @ObservationIgnored private var watchers = 0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var tick: Task<Void, Never>?
    @ObservationIgnored private var watch: ChoiceWatch<Choices>?

    /// What decides whether and when the closed notch needs an update.
    private struct Choices: Equatable {
        var showsClosed: Bool
        var options: CalendarOptions
        var hidden: Set<String>
    }

    init(preferences: Preferences, reader: any EventReading = EventReader(),
         openCall: @escaping @MainActor (MeetingLink, _ browser: String?) -> Void = { CalendarLinks.join($0, in: $1) }) {
        self.preferences = preferences
        self.reader = reader
        self.openCall = openCall
    }

    var calendar: Calendar { .autoupdatingCurrent }
    var today: Date { calendar.startOfDay(for: now) }
    var hidesEverything: Bool {
        guard let list, !list.sources.isEmpty else { return false }
        return list.sources.allSatisfy { preferences.values.hiddenCalendars.contains($0.id) }
    }

    var compact: CompactItem? {
        let events = announced
        let call = startingCall
        guard access == .granted, let next = call ?? NextEvent.due(in: events, at: now, notice: options.notice) else { return nil }
        let place = options.closedText == .place ? next.shortPlace : nil
        let title = NextEvent.short(place ?? next.title), wait = NextEvent.wait(next.start.timeIntervalSince(now))
        func item(_ text: String, leading: String? = nil) -> CompactItem {
            CompactItem(activity: .calendar, symbol: ActivityID.calendar.symbol, tint: Theme.red, text: text, leading: leading,
                        spoken: [next.title, NextEvent.spokenWait(next.start.timeIntervalSince(now)), place].compactMap { $0 }.joined(separator: ", "))
        }
        if call != nil {
            // Only the moment of the start is worth the extra width.
            let isStarting = now.timeIntervalSince(next.start) <= NextEvent.headsUp
            var call = item(wait, leading: isStarting ? NextEvent.short(place ?? next.title, limit: 24) : title)
            call.needsAttention = true
            return call
        }
        return switch options.closedText {
        case .time: item(wait)
        case .title: item(title)
        case .both, .place: item(wait, leading: title)
        }
    }

    /// The call to offer beside the camera, until it is joined.
    var startingCall: CalendarEvent? {
        options.announcesCalls && access == .granted ? NextEvent.startingCall(in: announced, at: now) : nil
    }

    /// The meeting to come back for in full screen, where there is no call to join.
    var startingMeeting: CalendarEvent? { access == .granted ? NextEvent.startingMeeting(in: announced, at: now) : nil }

    /// Worth offering for what the closed notch would still announce.
    func canSkip(_ event: CalendarEvent) -> Bool {
        preferences.values.showsWhileClosed(.calendar) && NextEvent.counts(event) && event.end > now && options.announces(event, calendar: calendar)
    }

    func isSkipped(_ event: CalendarEvent) -> Bool { skipped.contains(event.id) }

    /// Only jpy forgets about it. The event stays as it is.
    func skip(_ event: CalendarEvent, _ skips: Bool = true) {
        if skips { skipped.insert(event.id) } else { skipped.remove(event.id) }
        planTick()
    }

    /// The event beside the camera has a call that starts in a few minutes.
    var comingCall: CalendarEvent? {
        guard startingCall == nil, access == .granted, let next = NextEvent.due(in: announced, at: now, notice: options.notice), next.meeting != nil else { return nil }
        let wait = next.start.timeIntervalSince(now)
        return wait > NextEvent.headsUp && wait <= NextEvent.lookAhead ? next : nil
    }

    func join(_ event: CalendarEvent) {
        guard let meeting = event.meeting else { return }
        joinedID = event.id
        // A look into tomorrow's call must not silence everything until then.
        if NextEvent.isLive(event, at: now, notice: options.notice) { joined = max(joined, event.start) }
        openCall(meeting, options.callBrowser)
    }

    var browsers: [CallBrowser] { isDemo ? CallBrowser.samples : CallBrowser.installed() }

    var options: CalendarOptions { preferences.values.calendarOptions }

    private var announced: [CalendarEvent] { shown(soon).filter { $0.start > joined && $0.id != joinedID && !isSkipped($0) && options.announces($0, calendar: calendar) } }

    /// nil while that day is still loading.
    func schedule(for day: Date) -> DaySchedule? {
        // The end of the interval is a day that was not read.
        guard let nearby, nearby.interval.contains(day), day < nearby.interval.end else { return nil }
        return DaySchedule(day: day, events: shown(nearby.events), calendar: calendar)
    }

    /// The chosen day, then the days after it that have events. Once today is over, tomorrow comes along.
    func agenda() -> [DaySchedule]? {
        guard let first = schedule(for: selectedDay) else { return nil }
        let reach = max(options.daysAhead, selectedDay == today && first.isOver(at: now) ? 1 : 0)
        guard reach > 0 else { return [first] }
        let later = (1...min(reach, 31))
            .compactMap { DayStrip.shift(selectedDay, by: $0, calendar: calendar).flatMap(schedule) }
            .filter { !$0.events.isEmpty }
        return [first] + later
    }

    /// The first timed event after an empty day, as far as events are loaded.
    func nextEvent(after day: Date) -> CalendarEvent? {
        guard let nearby else { return nil }
        return NextEvent.upcoming(in: shown(nearby.events), after: max(day, now))
    }

    /// Today and tomorrow, read once for Search and the join shortcut. nil without access, which is not asked for here.
    func soonEvents() async -> [CalendarEvent]? {
        guard !isDemo else { return shown(soon) }
        guard await reader.access() == .granted, let days = span(from: calendar.startOfDay(for: Date()), before: 0, after: 2) else { return nil }
        return shown(await reader.events(in: days))
    }

    /// When something is planned, for Clocks. nil without access, which is not asked for here.
    func busyTimes(in interval: DateInterval) async -> [DateInterval]? {
        guard await reader.access() == .granted else { return nil }
        return shown(await reader.events(in: interval)).filter { !$0.isAllDay && !$0.isDeclined && !$0.isFree }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
    }

    private func shown(_ events: [CalendarEvent]) -> [CalendarEvent] {
        let hidden = preferences.values.hiddenCalendars
        return events.filter { !hidden.contains($0.calendarID) }.withoutCopies().filter(options.shows)
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        let center = NotificationCenter.default
        // After these the answer about access can be another one.
        let changes: [Notification.Name] = [.EKEventStoreChanged, NSApplication.didBecomeActiveNotification]
        observers = (changes + [.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange]).map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(asksAgain: changes.contains(name)) }
            }
        }
        watch = ChoiceWatch { [preferences] in
            let values = preferences.values
            return Choices(showsClosed: values.showsWhileClosed(.calendar), options: values.calendarOptions, hidden: values.hiddenCalendars)
        } onChange: { [weak self] _ in self?.refresh() }
    }

    func stop() {
        isRunning = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        watch = nil
        setVisible(false)
        tick?.cancel()
        tick = nil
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
            (nearby, openedID, month) = (nil, nil, nil)
            planTick()
        }
    }

    func escape() -> Bool {
        if draft != nil { cancelDraft() } else if openedID != nil { openedID = nil } else if month != nil { toggleMonth() } else { return false }
        return true
    }

    func select(_ day: Date) {
        selectedDay = calendar.startOfDay(for: day)
        (openedID, month) = (nil, nil)
        loadIfNeeded()
    }

    private func loadIfNeeded() {
        guard !isDemo, isVisible else { return }
        if let nearby, let needed = window(margin: 7), nearby.interval.contains(needed.start), nearby.interval.contains(needed.end) { return }
        load()
    }

    /// What the view needs: the shown month, or the days around the chosen one.
    private func window(margin: Int) -> DateInterval? {
        guard month != nil else { return span(from: selectedDay, before: margin, after: margin) }
        let days = weeks.joined()
        guard let first = days.first, let last = days.last else { return nil }
        return span(from: first, before: 0, after: 0).flatMap { start in span(from: last, before: 0, after: 1).map { DateInterval(start: start.start, end: $0.end) } }
    }

    func move(by days: Int) {
        if let day = DayStrip.shift(selectedDay, by: days, calendar: calendar) { select(day) }
    }

    // MARK: Month

    var weeks: [[Date]] {
        month.map { DayStrip.month(of: $0, firstWeekday: options.strip.firstWeekday ?? calendar.firstWeekday, calendar: calendar) } ?? []
    }

    func toggleMonth() {
        month = month == nil ? calendar.dateInterval(of: .month, for: selectedDay)?.start : nil
        openedID = nil
        loadIfNeeded()
    }

    func moveMonth(by count: Int) {
        guard let shown = month, let next = calendar.date(byAdding: .month, value: count, to: shown) else { return }
        month = calendar.dateInterval(of: .month, for: next)?.start
        loadIfNeeded()
    }

    // MARK: One event

    /// nil once it is gone from the calendar.
    var opened: CalendarEvent? {
        guard let openedID, let nearby else { return nil }
        return shown(nearby.events).first { $0.id == openedID }
    }

    func open(_ event: CalendarEvent?) { openedID = event?.id }

    /// Two events of one name on one day have a note each, told apart by the time.
    func startNote(for event: CalendarEvent, locale: Locale = .current) {
        let heading = event.noteHeading(calendar: calendar, locale: locale)
        guard !event.isAllDay else { return writeNote(heading, []) }
        let starts = shown(nearby?.events ?? []).filter { $0.noteHeading(calendar: calendar, locale: locale) == heading }.map(\.start)
        let timed = event.noteHeading(calendar: calendar, locale: locale, showsTime: true)
        // A note from before there was another event of that name belongs to the first one.
        let isFirst = starts.allSatisfy { $0 >= event.start }
        writeNote(starts.contains { $0 != event.start } ? timed : heading, isFirst ? [timed, heading] : [timed])
    }

    func copyLink(_ meeting: MeetingLink, to pasteboard: NSPasteboard = Clipboard.general) {
        Clipboard.write(to: pasteboard) { $0.setString(meeting.url.absoluteString, forType: .string) }
    }

    func requestAccess() {
        guard !isDemo else { return }
        Task {
            let before = access
            await reader.requestAccess()
            await askForAccess()
            requestFailed = access == before
        }
    }

    // MARK: Adding

    var parsedDraft: NewEvent? {
        draft.flatMap { QuickAdd.parse($0.text, on: selectedDay, now: now, calendar: calendar) }
    }

    var destination: CalendarSource? { list?.destination(preferring: preferences.values.newEventCalendar) }

    func cancelDraft() {
        if draft?.isSaving != true { draft = nil }
    }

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

    /// Typed in Search. What cannot be saved waits here as a draft, next to the reason.
    func add(_ text: String) {
        guard !isDemo, let event = QuickAdd.parse(text, on: today, now: now, calendar: calendar) else { return }
        let isFree = draft?.text.isEmpty != false
        Task {
            guard await reader.access() == .granted else {
                if isFree { draft = Draft(text: text) }
                return
            }
            do {
                try await reader.add(event, to: destination?.id ?? preferences.values.newEventCalendar)
                select(event.start)
                load()
            } catch {
                draft = Draft(text: isFree ? text : draft?.text ?? text, failure: "Could not add “\(event.title)”. \(error.localizedDescription)")
            }
        }
    }

    // MARK: Refreshing

    /// Keeps the list of calendars right until the task ends, also while Calendar is not in use. A new account shows up by itself.
    func watchAccounts() async {
        guard !isDemo else { return }
        watchers += 1
        refresh()
        let center = NotificationCenter.default
        let tokens = [
            center.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(asksAgain: true) }
            },
            // Back from System Settings, where the account was added or access given.
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncAccounts() }
            },
        ]
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
        tokens.forEach(center.removeObserver)
        watchers -= 1
    }

    func syncAccounts() {
        guard !isDemo else { return }
        Task {
            await reader.syncAccounts()
            refresh(asksAgain: true)
        }
    }

    /// Without access it is asked every time, because allowing it in System Settings is not always announced.
    func refresh(asksAgain: Bool = false) {
        guard !isDemo else { return }
        let wasOnToday = selectedDay == today
        now = Date()
        if wasOnToday || calendar.startOfDay(for: selectedDay) != selectedDay { selectedDay = today }
        if asksAgain || access != .granted {
            asking?.cancel()
            asking = Task { await askForAccess() }
        } else {
            show()
        }
    }

    private func askForAccess() async {
        let answer = await reader.access()
        guard !Task.isCancelled else { return }
        if access != answer { access = answer }
        show()
    }

    private func show() {
        guard access == .granted else {
            tick?.cancel()
            tick = nil
            (list, nearby, soon) = (nil, nil, [])
            return
        }
        requestFailed = false
        if !showsClosed { soon = [] }
        load()
        planTick()
    }

    /// A read in progress always finishes, then runs again if anything changed meanwhile.
    /// Cancelling it instead would never show events while changes keep arriving.
    private func load() {
        guard access == .granted, isVisible || showsClosed || watchers > 0 else { return }
        isStale = true
        guard loading == nil else { return }
        loading = Task { [weak self] in
            while self?.isStale == true { await self?.loadOnce() }
            self?.loading = nil
        }
    }

    private func loadOnce() async {
        isStale = false
        let around = isVisible ? window(margin: 15) : nil
        let next = showsClosed ? span(from: today, before: 0, after: 2) : nil
        let list = await reader.calendars()
        // Taking access away can look like having no calendars.
        if list.sources.isEmpty, await reader.access() != .granted { return refresh(asksAgain: true) }
        let soon = if let next { await reader.events(in: next) } else { [CalendarEvent]() }
        let nearby = if let around { Window(interval: around, events: await reader.events(in: around)) } else { Window?.none }
        guard access == .granted else { return }
        self.list = list
        self.soon = showsClosed ? soon : []
        self.nearby = isVisible ? nearby ?? self.nearby : nil
        planTick()
    }

    private func span(from day: Date, before: Int, after: Int) -> DateInterval? {
        guard let start = DayStrip.shift(day, by: -before, calendar: calendar),
              let end = DayStrip.shift(day, by: after, calendar: calendar) else { return nil }
        return DateInterval(start: start, end: end)
    }

    private var showsClosed: Bool { isRunning && preferences.values.showsWhileClosed(.calendar) }

    /// Reading events or waiting to update.
    var isWorking: Bool { tick != nil || loading != nil }

    /// One sleep until the next change. A new day arrives as a notification, so an empty calendar needs none.
    private func planTick() {
        tick?.cancel()
        tick = nil
        guard isRunning || isVisible, access == .granted,
              let next = isVisible ? NextEvent.nextMinute(after: Date())
                  : showsClosed ? NextEvent.nextChange(in: announced, after: Date(), notice: options.notice) : nil
        else { return }
        tick = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 0) + 0.05), tolerance: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            // Move to the new day before `now` does, or the selection stays on yesterday.
            guard calendar.isDateInToday(now) else { return refresh() }
            now = Date()
            planTick()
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
        func event(_ title: String, _ start: Date, _ end: Date, _ source: CalendarSource, allDay: Bool = false, declined: Bool = false, call: String? = nil,
                   place: String? = nil, notes: String? = nil, guests: [EventGuest] = []) -> CalendarEvent {
            CalendarEvent(item: title, title: title, start: start, end: end, isAllDay: allDay, isDeclined: declined, calendarID: source.id, color: source.color,
                          meeting: MeetingLink.find(in: [call]), place: place, notes: notes, guests: guests)
        }
        let google = CalendarAccount(id: "google", kind: .google, title: "Google (maya@example.com)")
        let iCloud = CalendarAccount(id: "icloud", kind: .iCloud, title: "iCloud")
        let work = CalendarSource(id: "work", title: "Work", account: google, color: Theme.blue)
        let home = CalendarSource(id: "home", title: "Home", account: iCloud, color: Theme.green)
        let family = CalendarSource(id: "family", title: "Family", account: iCloud, color: Theme.yellow)
        let birthdays = CalendarSource(id: "birthdays", title: "Birthdays", account: CalendarAccount(id: "birthdays", kind: .birthdays, title: "Birthdays"),
                                       color: Theme.violet, isWritable: false)
        let events = [
            event("Leo's birthday", at(0), at(23, 59), birthdays, allDay: true),
            event("Team standup", at(9, 30), at(9, 45), work, call: "https://meet.google.com/abc-defg-hij"),
            event("Design review", at(10, 17), at(11), work, call: "https://meet.google.com/abc-defg-hij",
                  place: "Studio 2, Harbour Street 14", notes: "Bring the new tiles.\nDrafts: https://example.com/drafts",
                  guests: [.init(name: "You", answer: .yes), .init(name: "Ana", answer: .yes), .init(name: "Sam", answer: .maybe), .init(name: "Leo", answer: .none)]),
            event("Lunch with Sam", at(12, 30), at(13, 30), home),
            event("Vendor demo", at(14), at(14, 30), work, declined: true, call: "https://zoom.us/j/123456789"),
            event("Write release notes", at(15), at(16), work),
            event("Climbing", at(18, 30), at(20), home, place: "Boulder Hall"),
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

    /// The day of the sample events, some minutes into the call at 10:17.
    func showDemoEvent() { openedID = nearby?.events.first { !$0.guests.isEmpty }?.id }

    /// Lunch, as it starts.
    func showDemoMeeting(place: String?) {
        guard let index = soon.firstIndex(where: { $0.title.hasPrefix("Lunch") }) else { return }
        soon[index].place = place
        now = soon[index].start
    }

    func showDemoCall(minutesLate: Int) { now += TimeInterval((5 + minutesLate) * 60) }
}
