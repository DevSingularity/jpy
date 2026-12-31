import AppKit
import EventKit
import Foundation
import os
import Testing
@testable import JPYKit

@Suite struct CalendarTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false, repeating: Bool = false) -> CalendarEvent {
        CalendarEvent(item: title, title: title, start: start, end: end, isAllDay: allDay, isRepeating: repeating, calendarID: "a", color: .red)
    }

    func schedule(_ day: Int, _ events: [CalendarEvent]) -> DaySchedule {
        DaySchedule(day: at(day, 12), events: events, calendar: calendar)
    }

    /// A stand-in for macOS. Whether the store really stays empty without this needs a real permission, which no test may ask for.
    @Test func theStoreStartsOverWhenAccessIsGivenLater() async {
        let answer = OSAllocatedUnfairLock(initialState: EKAuthorizationStatus.denied)
        let reader = EventReader { answer.withLock { $0 } }
        #expect(await reader.access() == .denied)
        answer.withLock { $0 = .fullAccess }
        #expect(await reader.access() == .granted)
        #expect(await reader.accessChanged(), "Refused first, so the store was made before")
        #expect(await !reader.accessChanged(), "Once is enough")
    }

    @Test func aStoreMadeWithAccessStaysAsItIs() async {
        let reader = EventReader { .fullAccess }
        #expect(await reader.access() == .granted)
        #expect(await !reader.accessChanged())
    }

    @Test func aYearlyEventHasANoteForEachYear() {
        let old = event("Taxes", at(8, 9), at(8, 10)), next = calendar.date(byAdding: .year, value: 1, to: old.start)!
        let headings = [old, event("Taxes", next, next + 3600)].map { $0.noteHeading(calendar: calendar, locale: Locale(identifier: "en_GB")) }
        #expect(headings == ["Taxes, 8 March 2026", "Taxes, 8 March 2027"])
    }

    @MainActor @Test func eventsWithOneNameOnOneDayHaveANoteEach() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-event-notes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let calendar = Calendar.current
        func at(_ day: Int, _ hour: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))! }
        let long = String(repeating: "Planning ", count: 9), september = calendar.date(byAdding: .day, value: 204, to: at(10, 9))!
        let nine = event("Standup", at(10, 9), at(10, 10)), three = event("Standup", at(10, 15), at(10, 16)), other = event("Lunch", at(10, 12), at(10, 13))
        let tomorrow = event("Standup", at(11, 9), at(11, 10)), whole = event("Fair", at(10), at(11), allDay: true), fair = event("Fair", at(10, 11), at(10, 12))
        let early = event(long, september, september + 3600), late = event(long, september + 7200, september + 9000)
        let model = CalendarModel(preferences: Preferences(defaults: nil), reader: CountingReader(events: [nine, three, other, tomorrow, whole, fair, early, late]))
        let notes = NotesModel(directory: folder, notificationCenter: NotificationCenter())
        notes.start()
        model.writeNote = { notes.open(heading: $0, known: $1) }
        func note(_ event: CalendarEvent) -> String {
            model.startNote(for: event, locale: Locale(identifier: "en_GB"))
            return String(notes.text.prefix { !$0.isNewline })
        }
        // Started while it was the only one of its name that day, or before the time was in there.
        notes.open(heading: "Standup, 10 March 2026")
        notes.text += "Ask Ana"
        model.setVisible(true)
        defer { model.stop() }
        model.select(at(10))
        try await eventually("loads") { model.schedule(for: at(10)) != nil }

        #expect(note(three) == "Standup, 10 March 2026, 15:00")
        notes.text += "Later"
        #expect(note(nine) == "Standup, 10 March 2026" && notes.text.hasSuffix("Ask Ana"), "The first one keeps the note that was there")
        #expect(note(three) == "Standup, 10 March 2026, 15:00" && notes.text.hasSuffix("Later") && notes.notes.count == 2)
        #expect([other, tomorrow, whole, fair].map(note) == ["Lunch, 10 March 2026", "Standup, 11 March 2026", "Fair, 10 March 2026", "Fair, 10 March 2026, 11:00"])
        model.select(september)
        try await eventually("loads September") { model.schedule(for: september) != nil }
        #expect(note(early) != note(late), "A long name leaves room for the time")
    }

    @MainActor @Test func onlyALaterDayCanBeCountedDownTo() async throws {
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        func on(_ days: Int, _ hour: Int = 9) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: days, to: today)!)! }
        let later = event("Dinner", on(3, 23), on(4, 1), repeating: true), whole = event("Fair", on(5, 0), on(6, 0), allDay: true)
        let model = CalendarModel(preferences: Preferences(defaults: nil), reader: CountingReader(events: [later, whole]))
        var wishes: [CountdownWish] = []
        model.countDown = { wishes.append($0) }
        #expect([event("Now", on(0, 23), on(1, 1)), event("Old", on(-1), on(-1, 10)), event("Trip", on(-1, 0), on(2, 0), allDay: true)].allSatisfy { !model.canCountDown(to: $0) })
        for found in [later, whole] {
            #expect(model.canCountDown(to: found))
            model.startCountdown(to: found)
        }
        let first = WallDay(today, in: calendar.timeZone)
        #expect(wishes == [CountdownWish(title: "Dinner", day: first.adding(3), isRepeating: true), CountdownWish(title: "Fair", day: first.adding(5))])
    }

    @Test func stripCrossesDaylightSaving() {
        // Clocks go forward on 8 March 2026 in New York.
        let days = DayStrip.days(around: at(8, 15), count: 5, calendar: calendar)
        #expect(days == [at(6), at(7), at(8), at(9), at(10)])
        #expect(days[3].timeIntervalSince(days[2]) == 23 * 3600)
    }

    @Test func stripSurvivesAMissingMidnight() {
        // Santiago skips midnight on 6 September 2026.
        var santiago = calendar
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!
        let noon = santiago.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 12))!
        let days = DayStrip.days(around: noon, count: 5, calendar: santiago)
        #expect(days.map { santiago.component(.day, from: $0) } == [4, 5, 6, 7, 8])
        #expect(days.allSatisfy { santiago.startOfDay(for: $0) == $0 })
    }

    @Test func shortDayKeepsItsLastHour() {
        let late = event("Late", at(8, 23), at(8, 23, 30))
        #expect(schedule(8, [late]).events.count == 1)
        #expect(schedule(9, [late]).events.isEmpty)
    }

    @Test func allDayComesFirstThenByStart() {
        let events = [event("B", at(10, 14), at(10, 15)), event("A", at(10, 9), at(10, 10)), event("Trip", at(10), at(10, 23, 59), allDay: true)]
        #expect(schedule(10, events).events.map(\.title) == ["Trip", "A", "B"])
    }

    @Test func multiDayEventReadsRightOnEachDay() {
        let trip = event("Trip", at(10, 9), at(12, 17))
        let locale = Locale(identifier: "en_GB")
        func text(_ day: Int) -> String { schedule(day, [trip]).timeText(for: trip, locale: locale, timeZone: calendar.timeZone) }
        #expect(schedule(9, [trip]).events.isEmpty)
        #expect(text(10) == "From 9:00")
        #expect(text(11) == "All day")
        #expect(text(12) == "Until 17:00")
        #expect(schedule(13, [trip]).events.isEmpty)
    }

    @Test func endingAtMidnightStaysOnItsDay() {
        let party = event("Party", at(10, 20), at(11))
        #expect(schedule(10, [party]).events.count == 1)
        #expect(schedule(11, [party]).events.isEmpty)
    }

    @Test func timesFollowTheLocale() {
        let lunch = event("Lunch", at(10, 13), at(10, 14))
        let day = schedule(10, [lunch])
        #expect(day.timeText(for: lunch, locale: Locale(identifier: "en_US"), timeZone: calendar.timeZone).contains("PM"))
        #expect(day.timeText(for: lunch, locale: Locale(identifier: "de_DE"), timeZone: calendar.timeZone).contains("13:00"))
    }

    @Test func nowLineSitsAfterStartedEvents() {
        let day = schedule(10, [event("All", at(10), at(10, 23, 59), allDay: true), event("Past", at(10, 8), at(10, 9)),
                                event("Running", at(10, 9), at(10, 11)), event("Next", at(10, 12), at(10, 13))])
        #expect(day.nowIndex(at: at(10, 10)) == 3)
        #expect(day.nowIndex(at: at(10, 20)) == 4)
        #expect(day.nowIndex(at: at(11, 10)) == nil)
        #expect(day.events.map { day.isPast($0, at: at(10, 10)) } == [false, true, false, false])
    }

    @Test func closedNotchFollowsTheNotice() {
        let events = [event("Call", at(10, 10), at(10, 11)), event("Holiday", at(10), at(10, 23, 59), allDay: true)]
        func due(_ now: Date, _ notice: Int = 15) -> String? { NextEvent.due(in: events, at: now, notice: notice)?.title }
        #expect(due(at(10, 9, 44)) == nil)
        #expect(due(at(10, 9, 45)) == "Call")
        #expect(due(at(10, 9, 45), 5) == nil && due(at(10, 9), 60) == "Call")
        #expect(due(at(10, 10, 4)) == "Call" && due(at(10, 10, 5)) == nil)
        #expect(NextEvent.wait(280) == "in 5m" && NextEvent.wait(0) == "now")
    }

    @Test func closedNotchSleepsUntilThereIsNews() {
        let events = [event("Call", at(10, 10), at(10, 11))]
        func next(_ now: Date) -> Date? { NextEvent.nextChange(in: events, after: now, notice: 15) }
        #expect(next(at(10, 7)) == at(10, 9, 45))
        #expect(next(at(10, 9, 50) + 12) == at(10, 9, 51))
        #expect(next(at(10, 10, 6)) == nil)
    }

    @Test func longTitlesAreCutAtAWord() {
        #expect(NextEvent.short("Team standup") == "Team standup")
        #expect(NextEvent.short("Design review") == "Design review")
        #expect(NextEvent.short("Quarterly planning with everyone") == "Quarterly…")
        #expect(NextEvent.short("Q3 Donaudampfschifffahrt") == "Q3 Donaudampf…")
    }

    // MARK: Options

    @Test func savedOptionsFromBeforeStillLoad() {
        let values = Preferences.decode(Data(#"{"newEventCalendar":"work","calendarOptions":{"notice":30,"closedText":"time"}}"#.utf8))
        #expect(values.newEventCalendar == "work" && values.calendarOptions.notice == 30 && values.calendarOptions.closedText == .time)
        #expect(values.calendarOptions.showsAllDay && values.calendarOptions.workEnd == 18)
        #expect(Preferences.decode(Data(#"{"calendarOptions":{}}"#.utf8)).calendarOptions == CalendarOptions())
    }

    @Test func declinedEventsNeverSpeakUp() {
        var declined = event("Demo", at(10, 10), at(10, 11))
        declined.isDeclined = true
        declined.meeting = call("https://zoom.us/j/123456789")
        var options = CalendarOptions()
        #expect(!options.shows(declined))
        options.showsDeclined = true
        #expect(options.shows(declined))
        #expect(NextEvent.due(in: [declined], at: at(10, 9, 55), notice: 15) == nil)
        #expect(!NextEvent.offersCall(declined, among: [declined], at: at(10, 10)))
        #expect(NextEvent.startingCall(in: [declined], at: at(10, 10)) == nil)
        #expect(schedule(10, [declined]).dots.isEmpty)
    }

    @Test func workingHoursLeaveOutEveningsAndWeekends() {
        var options = CalendarOptions()
        // Tuesday 10 and Saturday 14 March 2026.
        let starts = [at(10, 8, 59), at(10, 9), at(10, 17, 59), at(10, 18), at(14, 10)]
        func heard() -> [Bool] { starts.map { options.announces(event("x", $0, $0 + 60), calendar: calendar) } }
        #expect(heard() == [true, true, true, true, true])
        options.keepsWorkingHours = true
        #expect(heard() == [false, true, true, false, false])
    }

    @Test func weekStripStartsWhereAsked() {
        func first(_ strip: CalendarOptions.Strip, _ day: Int) -> Date? {
            let days = DayStrip.days(for: strip, showing: at(day, 15), count: 5, calendar: calendar)
            #expect(days.count == (strip == .centred ? 5 : 7) && days.contains(at(day)))
            return days.first
        }
        // Wednesday 11 March, then Sunday 8 March, when the clocks change.
        #expect([first(.centred, 11), first(.monday, 11), first(.sunday, 11), first(.saturday, 11)] == [at(9), at(9), at(8), at(7)])
        #expect([first(.monday, 8), first(.sunday, 8)] == [at(2), at(8)])
    }

    @MainActor @Test func tileAndClosedNotchFollowOptionsAtOnce() {
        let preferences = Preferences(defaults: nil), model = CalendarModel(preferences: preferences)
        model.loadDemo()
        #expect(model.compact?.leading == "Design review" && model.compact?.text == "in 5m")
        preferences.values.calendarOptions.closedText = .title
        #expect(model.compact?.leading == nil && model.compact?.text == "Design review")
        preferences.values.calendarOptions.notice = 5
        #expect(model.compact != nil)
        #expect(model.agenda()?.count == 1)
        preferences.values.calendarOptions.daysAhead = 2
        #expect(model.agenda()?.count == 3)
        preferences.values.calendarOptions.daysAhead = 1_000_000_000
        #expect(ContinuousClock().measure { _ = model.agenda() } < .seconds(1), "a saved number from elsewhere")
        preferences.values.calendarOptions.daysAhead = 2
        let titles = { model.agenda()?.first?.events.map(\.title) ?? [] }
        #expect(titles().contains("Leo's birthday") && !titles().contains("Vendor demo"))
        preferences.values.calendarOptions.showsAllDay = false
        preferences.values.calendarOptions.showsDeclined = true
        #expect(!titles().contains("Leo's birthday") && titles().contains("Vendor demo"))
    }

    @MainActor @Test func callWidensTheClosedNotchAndNothingIsReadWhenOff() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.compactOrder = []
        // It stands still, or a busy machine gets past the start before the end of the test.
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 10))!
        var soon = event("Weekly sync", now + 40, now + 1800)
        soon.meeting = call("https://meet.google.com/abc-defg-hij")
        let reader = CountingReader(events: [soon]), model = CalendarModel(preferences: preferences, reader: reader, clock: { now })
        model.start()
        model.refresh()
        #expect(model.compact == nil && !model.isWorking)

        preferences.values.compactOrder = [.calendar]
        try await eventually("reads once shown") { model.compact != nil }
        #expect(model.compact?.leading == "Weekly sync" && model.compact?.text == "in 1m")
        #expect(model.compact?.needsAttention == true && model.startingCall?.title == "Weekly sync")
        preferences.values.calendarOptions.announcesCalls = false
        #expect(model.compact?.leading == "Weekly sync" && model.compact?.text == "in 1m")
        #expect(model.compact?.needsAttention == false && model.startingCall == nil)

        preferences.values.compactOrder = []
        try await eventually("stops") { model.compact == nil && !model.isWorking }
        model.refresh()
        #expect(!model.isWorking)
        model.stop()
    }

    @Test func aCallIsOfferedUntilTenMinutesIn() {
        func call(_ title: String, _ start: Date, _ end: Date) -> CalendarEvent {
            var event = event(title, start, end)
            event.meeting = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])
            return event
        }
        let first = call("First", at(10, 10), at(10, 11)), second = call("Second", at(10, 10, 5), at(10, 11))
        func offered(_ now: Date, _ events: [CalendarEvent]) -> String? { NextEvent.startingCall(in: events, at: now)?.title }
        #expect(offered(at(10, 9, 58), [first]) == nil && offered(at(10, 9, 59), [first]) == "First")
        #expect(offered(at(10, 10, 10), [first]) == "First" && offered(at(10, 10, 11), [first]) == nil)
        #expect(offered(at(10, 10, 4), [first, second]) == "Second")
        #expect(offered(at(10, 10, 4), [call("Short", at(10, 10), at(10, 10, 3))]) == nil)
        // The closed notch keeps looking until the offer is over.
        #expect(NextEvent.nextChange(in: [first], after: at(10, 10, 8), notice: 15) == at(10, 10, 9))
    }

    @MainActor @Test func aSkippedEventMakesRoomForTheNext() throws {
        let preferences = Preferences(defaults: nil), model = CalendarModel(preferences: preferences)
        model.loadDemo()
        let review = try #require(model.agenda()?.first?.events.first { $0.title == "Design review" })
        #expect(model.canSkip(review))
        model.skip(review)
        #expect(model.isSkipped(review) && model.compact == nil)
        model.showDemoCall(minutesLate: 0)
        #expect(model.startingCall == nil, "Nor is its call offered")
        #expect(model.agenda()?.first?.events.contains(review) == true, "It stays on the tile")
        model.skip(review, false)
        #expect(model.startingCall == review)
        // There is nothing to skip where nothing is announced.
        preferences.values.compactOrder = []
        #expect(!model.canSkip(review))
        preferences.values.compactOrder = [.calendar]
        #expect(!model.canSkip(event("Trip", at(10), at(10, 23, 59), allDay: true)))
        #expect(!model.canSkip(event("Over", at(10, 8), at(10, 9))))
    }

    @MainActor @Test func theClosedNotchCanSayWhere() {
        let preferences = Preferences(defaults: nil), model = CalendarModel(preferences: preferences)
        preferences.values.calendarOptions.closedText = .place
        model.loadDemo()
        #expect(model.compact?.leading == "Studio 2" && model.compact?.text == "in 5m")
        #expect(model.compact?.spokenText.contains("Design review") == true && model.compact?.spokenText.contains("Studio 2") == true)
        model.showDemoCall(minutesLate: 0)
        #expect(model.compact?.leading == "Studio 2")
        model.showDemoMeeting(place: nil)
        #expect(model.compact?.leading == "Lunch with Sam", "Without a place, its title")
    }

    @Test func theShortPlaceIsThePartToWalkTo() {
        func short(_ place: String?) -> String? {
            var event = event("A", at(10, 10), at(10, 11))
            event.place = place
            return event.shortPlace
        }
        #expect(short("Studio 2, Harbour Street 14") == "Studio 2" && short("Apple Park\nCupertino CA") == "Apple Park")
        #expect(short("https://zoom.us/j/1") == nil && short(" , ") == nil && short(nil) == nil)
    }

    @Test func onlyAMeetingWithSomebodyOrSomewhereCounts() {
        var room = event("Room", at(10, 10), at(10, 11)), people = room, own = room, call = room, free = room
        (people.item, own.item, call.item, free.item) = ("people", "own", "call", "free")
        (room.place, people.guests, call.place) = ("Room 4", [EventGuest(name: "Ana", answer: .yes)], "Room 4")
        call.meeting = MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])
        (free.place, free.isFree) = ("Office", true)
        func found(_ event: CalendarEvent, _ now: Date) -> Bool { NextEvent.startingMeeting(in: [event], at: now) != nil }
        #expect(found(room, at(10, 9, 59)) && found(room, at(10, 10, 1)) && found(people, at(10, 10)))
        #expect(!found(room, at(10, 9, 58)) && !found(room, at(10, 10, 2)))
        #expect(!found(own, at(10, 10)) && !found(call, at(10, 10)) && !found(free, at(10, 10)))
    }

    @MainActor @Test func joiningEndsTheOffer() throws {
        var opened: [URL] = []
        let model = CalendarModel(preferences: Preferences(defaults: nil), openCall: { link, _ in opened.append(link.url) })
        model.loadDemo()
        model.showDemoCall(minutesLate: 4)
        let call = try #require(model.startingCall)
        #expect(model.compact?.needsAttention == true)
        model.join(call)
        #expect(opened == [call.meeting?.url] && model.startingCall == nil && model.compact == nil)
    }

    @MainActor @Test func callsOpenInTheChosenBrowser() throws {
        var browsers: [String?] = []
        let preferences = Preferences(defaults: nil)
        let model = CalendarModel(preferences: preferences, openCall: { browsers.append($1) })
        model.loadDemo()
        model.showDemoCall(minutesLate: 1)
        let call = try #require(model.startingCall)
        model.join(call)
        preferences.values.calendarOptions.callBrowser = "com.example.browser"
        model.join(call)
        #expect(browsers == [nil, "com.example.browser"])
    }

    @Test func aBrowserThatIsGoneLeavesTheUsualOne() {
        let browsers = CallBrowser.samples
        #expect(CallBrowser.steps(for: nil, among: browsers) == [.usual])
        #expect(CallBrowser.steps(for: "com.example.gone", among: browsers) == [.usual])
        // Links that belong to an app go there first, whatever the browser.
        #expect(CallBrowser.steps(for: browsers[1].id, among: browsers) == [.ownApp, .browser(browsers[1].url), .usual])
        #expect(CallBrowser.list(browsers + browsers).map(\.name) == ["Firefox", "Google Chrome", "Safari"])
    }

    @MainActor @Test func onlyBrowsersAreOffered() {
        let ids = CallBrowser.installed().map(\.id)
        #expect(ids.contains("com.apple.Safari") && !ids.contains("com.apple.TextEdit"))
    }

    @MainActor @Test func tomorrowComesAlongOnceTodayIsOver() {
        let preferences = Preferences(defaults: nil), model = CalendarModel(preferences: preferences)
        model.loadDemo()
        #expect(model.agenda()?.count == 1)
        // From 10:17 to after climbing ends at 20:00.
        model.showDemoCall(minutesLate: 9 * 60 + 40)
        #expect(model.agenda()?.count == 1)
        model.showDemoCall(minutesLate: 10)
        #expect(model.agenda()?.map { $0.events.map(\.title) }.last == ["Dentist"] && model.agenda()?.count == 2)
        model.select(model.today.addingTimeInterval(-86400))
        #expect(model.agenda()?.count == 1, "only for today")
    }

    @Test func aDayWithNothingTimedIsNotOver() {
        let day = DaySchedule(day: at(10), events: [event("Trip", at(10), at(11), allDay: true)], calendar: calendar)
        #expect(!day.isOver(at: at(10, 23)))
    }

    @MainActor @Test func theCallLinkCanBeCopied() throws {
        let pasteboard = NSPasteboard.withUniqueName(), model = CalendarModel(preferences: Preferences(defaults: nil))
        defer { pasteboard.releaseGlobally() }
        model.copyLink(try #require(call("https://meet.google.com/abc-defg-hij")), to: pasteboard)
        #expect(pasteboard.string(forType: .string) == "https://meet.google.com/abc-defg-hij")
    }

    @Test func eventLinksNameTheOccurrence() {
        let once = event("AB-1", at(10, 9), at(10, 10))
        #expect(CalendarLinks.url(for: once)?.absoluteString == "ical://ekevent/AB-1?method=show&options=more")
        let weekly = event("AB-1", at(10, 9), at(10, 10), repeating: true)
        #expect(CalendarLinks.url(for: weekly)?.absoluteString == "ical://ekevent/20260310T130000Z/AB-1?method=show&options=more")
    }

    @MainActor @Test func hiddenCalendarsDisappear() {
        let preferences = Preferences(defaults: nil)
        let model = CalendarModel(preferences: preferences)
        model.loadDemo()
        #expect(model.compact?.text == "in 5m")
        preferences.values.hiddenCalendars = ["work"]
        #expect(model.compact == nil)
        #expect(model.schedule(for: model.selectedDay)?.events.contains { $0.calendarID == "work" } == false)
    }

    // MARK: Calls

    private func call(_ text: String) -> MeetingLink? { MeetingLink.find(in: [text]) }

    @Test(arguments: [
        ("Join https://us02web.zoom.us/j/123456?pwd=abc now", "Zoom"),
        ("https://meet.google.com/abc-defg-hij", "Google Meet"),
        ("<a href=\"https://teams.microsoft.com/l/meetup-join/19%3ameeting/0?context=x\">Join</a>", "Teams"),
        ("https://teams.live.com/meet/9312345?p=abc", "Teams"),
        ("https://acme.webex.com/acme/j.php?MTID=m1", "Webex"),
        ("https://acme.webex.com/meet/ana", "Webex"),
        ("meet.google.com/abc-defg-hij", "Google Meet"),
        ("Room 4, zoom.us/j/123456", "Zoom"),
        ("<a href=\"https://www.google.com/url?q=https://us02web.zoom.us/j/1%3Fpwd%3Dx&amp;sa=D\">Join</a>", "Zoom"),
        ("https://app.slack.com/huddle/T1/C1", "Slack"),
        ("https://facetime.apple.com/join#v=1&p=x", "FaceTime"),
        ("https://eur01.safelinks.protection.outlook.com/?url=https%3A%2F%2Fzoom.us%2Fj%2F1&data=x", "Zoom"),
    ])
    func findsCalls(text: String, service: String) { #expect(call(text)?.service == service) }

    @Test(arguments: [
        "http://zoom.us/j/123", "https://www.google.com/url?q=https://evil.com/j/1", "https://www.google.com/url?q=https://zoom.us.evil.com/j/1", "zoom.us.evil.com/j/1",
        "https://zoom.us.evil.com/j/123", "https://notzoom.us/j/123", "https://zoom.us@evil.com/j/123",
        "https://zoom.us/u/abc", "https://support.zoom.us/hc/en-us", "https://teams.microsoft.com/meetingOptions/?id=1",
        "https://acme.webex.com/acme/globalcallin.php?MTID=1", "https://meet.google.com/", "https://tel.meet/abc-defg-hij?pin=1",
        "https://a.safelinks.protection.outlook.com/?url=https%3A%2F%2Fevil.com%2Fj%2F1", "zoommtg://zoom.us/join?confno=1",
    ])
    func ignoresEverythingElse(text: String) { #expect(call(text) == nil) }

    @Test func linkFieldWinsOverNotes() {
        let link = MeetingLink.find(in: [nil, "Room 4", "https://zoom.us/u/list https://zoom.us/j/9 https://meet.google.com/abc-defg-hij"])
        #expect(link?.url.absoluteString == "https://zoom.us/j/9")
    }

    @Test func callIsOfferedForCurrentAndNext() {
        func call(_ title: String, _ start: Date, _ end: Date) -> CalendarEvent {
            var event = event(title, start, end)
            event.meeting = MeetingLink(URL(string: "https://zoom.us/j/1")!)
            return event
        }
        let events = [call("Over", at(10, 8), at(10, 9)), call("Running", at(10, 9), at(10, 11)), call("Next", at(10, 12), at(10, 13)), call("Later", at(10, 14), at(10, 15))]
        #expect(events.map { NextEvent.offersCall($0, among: events, at: at(10, 10)) } == [false, true, true, false])
        #expect(NextEvent.wait(7200) == "in 2h")
        #expect(NextEvent.wait(8000) == "in 2h 14m")
    }

    // MARK: Quick add

    /// The system detector reads relative days from the real clock.
    private func add(_ text: String, on day: Date? = nil) -> NewEvent? {
        QuickAdd.parse(text, on: day ?? Date(), now: Date(), calendar: .current)
    }

    private func today(plus days: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        let day = DayStrip.shift(Date(), by: days, calendar: .current)!
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    @Test(arguments: ["Lunch 1pm tomorrow", "Lunch at 1pm tomorrow", "Lunch tomorrow at 1pm", "tomorrow 1pm Lunch"])
    func readsTitleDayAndTime(text: String) {
        #expect(add(text) == NewEvent(title: "Lunch", start: today(plus: 1, 13), end: today(plus: 1, 14), isAllDay: false))
    }

    @Test func joinsADayAndTimeWrittenApart() {
        #expect(add("Lunch 1pm with Sam tomorrow") == NewEvent(title: "Lunch with Sam", start: today(plus: 1, 13), end: today(plus: 1, 14), isAllDay: false))
    }

    @Test func rangeSetsTheEnd() {
        let event = add("Standup 9:30-9:45 tomorrow")
        #expect(event?.title == "Standup")
        #expect(event?.end == today(plus: 1, 9, 45))
    }

    @Test func noTimeMeansAllDay() {
        #expect(add("Conference tomorrow") == NewEvent(title: "Conference", start: today(plus: 1), end: today(plus: 1), isAllDay: true))
        #expect(add("Lunch 12pm tomorrow")?.isAllDay == false)
        #expect(add("Lunch tomorrow at noon")?.start == today(plus: 1, 12))
    }

    @Test func timeAloneLandsOnTheChosenDay() {
        #expect(add("Call Ana 3pm", on: today(plus: 4))?.start == today(plus: 4, 15))
        #expect(add("Buy 3 apples", on: today(plus: 4)) == NewEvent(title: "Buy 3 apples", start: today(plus: 4), end: today(plus: 4), isAllDay: true))
        #expect(add("Dentist 12 March 2031 at 13:00")?.start == Calendar.current.date(from: DateComponents(year: 2031, month: 3, day: 12, hour: 13)))
    }

    @Test func nothingToSaveWithoutATitle() {
        #expect(add("") == nil)
        #expect(add("1pm tomorrow") == nil)
    }

    // MARK: Accounts and loading

    @Test func accountsNameTheirProvider() {
        #expect(EventReader.account(id: "1", title: "ana@gmail.com", type: .calDAV).kind == .google)
        #expect(EventReader.account(id: "2", title: "iCloud", type: .calDAV).kind == .iCloud)
        #expect(EventReader.account(id: "3", title: "ana@work.com", type: .calDAV).title == "ana@work.com")
        #expect(EventReader.account(id: "4", title: "Default", type: .local).title == "On this Mac")
    }

    @MainActor @Test func newEventsGoToAWritableCalendar() {
        let model = CalendarModel(preferences: Preferences(defaults: nil))
        model.loadDemo()
        #expect(model.list?.destination(preferring: "work")?.id == "work")
        #expect(model.list?.destination(preferring: "birthdays")?.id == "home")
        #expect(model.list?.destination(preferring: "gone")?.id == "home")
    }

    @MainActor @Test func loadingEndsWhileChangesKeepArriving() async throws {
        let model = CalendarModel(preferences: Preferences(defaults: nil), reader: SlowReader())
        model.setVisible(true)
        #expect(model.schedule(for: model.selectedDay) == nil)
        // Refreshes arrive faster than a read finishes.
        try await eventually("loads during refreshes") {
            model.refresh()
            return model.schedule(for: model.selectedDay) != nil
        }

        model.setVisible(false)
        #expect(model.schedule(for: model.selectedDay) == nil)
        model.setVisible(true)
        try await eventually("loads again") { model.schedule(for: model.selectedDay) != nil }
        model.stop()
    }

    // MARK: Month and one event

    @Test func monthCoversWholeWeeks() {
        let march = DayStrip.month(of: at(11), firstWeekday: 2, calendar: calendar)
        #expect(march.count == 6 && march.allSatisfy { $0.count == 7 })
        #expect(march[0][6] == at(1) && march[5][1] == at(31) && march[5][6] == at(36))
        #expect(DayStrip.month(of: at(11), firstWeekday: 1, calendar: calendar).count == 5)
    }

    @MainActor @Test func aDayFromTheMonthIsChosen() async throws {
        let model = CalendarModel(preferences: Preferences(defaults: nil), reader: SlowReader())
        model.setVisible(true)
        model.toggleMonth()
        model.moveMonth(by: 5)
        let last = try #require(model.weeks.last?.last)
        try await eventually("reads the shown month") { model.schedule(for: last) != nil }
        model.select(last)
        #expect(model.month == nil && model.selectedDay == last)
        try await eventually("reads around the day") { model.schedule(for: last + 5 * 86400) != nil }
        model.stop()
    }

    @MainActor @Test func anEventOpensInPlace() async throws {
        var review = event("Review", Date(), Date() + 3600)
        review.place = "Studio 2\n Harbour Street 14"
        let model = CalendarModel(preferences: Preferences(defaults: nil), reader: CountingReader(events: [review]))
        model.setVisible(true)
        try await eventually("loads") { model.schedule(for: model.selectedDay) != nil }
        model.open(review)
        #expect(model.opened == review && review.shownPlace == "Studio 2, Harbour Street 14")
        model.move(by: 1)
        #expect(model.opened == nil)
        review.place = "https://meet.google.com/abc-defg-hij"
        #expect(review.shownPlace == nil)
        model.stop()
    }

    @Test func guestsAndNotesReadWell() {
        let guests = [EventGuest(name: "You", answer: .yes), .init(name: "Leo", answer: .no), .init(name: "Ana", answer: .yes), .init(name: "Sam", answer: .yes)]
        #expect(EventGuest.lines(guests, limit: 2) == ["Going: You, Ana and 1 more", "Not going: Leo"])
        #expect(EventNotes.plain(#"<p>Hi &amp; <b>welcome</b></p><ul><li>One</li><li><a href="https://a.b/c">Plan</a></li></ul>"#) == "Hi & welcome\n\n- One\n- Plan (https://a.b/c)")
        #expect(EventNotes.plain("a < b\n\n\n\nc > d") == "a < b\n\nc > d")
        let links = EventNotes.linked("See https://a.b/c and file:///etc/hosts").runs.compactMap(\.link)
        #expect(links.map(\.absoluteString) == ["https://a.b/c"])
    }

    @MainActor @Test func aLookAtTomorrowsCallLeavesTodayAlone() throws {
        let model = CalendarModel(preferences: Preferences(defaults: nil), openCall: { _, _ in })
        model.loadDemo()
        model.showDemoCall(minutesLate: 1)
        let call = try #require(model.startingCall)
        var later = call
        (later.item, later.start, later.end) = ("later", call.start + 86400, call.end + 86400)
        model.join(later)
        #expect(model.startingCall == call)
        // Going back to an earlier one does not offer this one again.
        model.join(call)
        var earlier = call
        (earlier.item, earlier.start) = ("earlier", call.start - 600)
        model.join(earlier)
        #expect(model.startingCall == nil)
    }

    @MainActor @Test func theListReachesAsFarAsItSays() async throws {
        let preferences = Preferences(defaults: nil), calendar = Calendar.current
        let reach = try #require(CalendarOptions.reaches.max())
        preferences.values.calendarOptions.daysAhead = reach
        let day = try #require(DayStrip.shift(Date(), by: 9, calendar: calendar)), last = try #require(DayStrip.shift(day, by: reach, calendar: calendar))
        let trip = event("Trip", last + 9 * 3600, last + 10 * 3600)
        let model = CalendarModel(preferences: preferences, reader: CountingReader(events: [trip]))
        model.setVisible(true)
        try await eventually("loads") { model.schedule(for: model.selectedDay) != nil }
        model.move(by: 9)
        try await eventually("shows the last day of the list") { model.agenda()?.last?.events == [trip] }
        model.stop()
    }

    @MainActor @Test(.enabled(if: reachesButtons)) func arrowsPassAnEventThatLastsSeveralDays() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.calendarOptions.daysAhead = 2
        let day = Calendar.current.startOfDay(for: Date()), hour = 3600.0
        let found = [event("Conference", day + 9 * hour, day + 36 * hour), event("Workshop", day + 38 * hour, day + 39 * hour)]
        let model = CalendarModel(preferences: preferences, reader: CountingReader(events: found))
        model.setVisible(true)
        defer { model.stop() }
        try await eventually("loads") { model.agenda()?.count == 2 }
        let walk = KeyboardWalk(EventList(model: model, isWide: true), size: CGSize(width: 400, height: 240))
        defer { walk.close() }
        for _ in 0..<10 where walk.focus?.label.hasPrefix("Conference") != true { walk.press(.tab) }
        let first = walk.focus
        walk.press(.down)
        #expect(walk.focus?.label.hasPrefix("Conference") == true && walk.focus != first)
        walk.press(.down)
        #expect(walk.focus?.label.hasPrefix("Workshop") == true)
        walk.press(.up)
        walk.press(.up)
        #expect(walk.focus == first)
    }

    @Test func anOpenEventSaysWhichDayItIs() {
        let locale = Locale(identifier: "en_GB")
        func when(_ event: CalendarEvent, from day: Int) -> String { event.when(seenFrom: at(day), calendar: calendar, locale: locale).replacing("\u{2009}", with: "") }
        #expect(when(event("Review", at(10, 9), at(10, 10)), from: 10) == "09:00–10:00")
        #expect(when(event("Review", at(11, 9), at(11, 10)), from: 10) == "Wed 11 Mar, 09:00–10:00")
        #expect(when(event("Night train", at(10, 22), at(11, 10)), from: 11) == "Tue 10 Mar, 22:00 to Wed 11 Mar, 10:00")
        #expect(when(event("Trip", at(10), at(12, 23, 59), allDay: true), from: 11) == "Tue 10 Mar to Thu 12 Mar")
        #expect(when(event("Holiday", at(10), at(11), allDay: true), from: 10) == "All day")
    }

    @Test func aLongNoteSaysItGoesOn() {
        let link = "https://example.com/plan/12345"
        let cut = EventNotes.cut(String(repeating: "word ", count: 797) + link)
        #expect(cut.hasSuffix("word …") && EventNotes.linked(cut).runs.allSatisfy { $0.link == nil }, "Half a link opens the wrong page")
        #expect(EventNotes.cut("Short") == "Short" && TaskItem.note(String(repeating: "word ", count: 797) + link)?.hasSuffix("…") == true)
        #expect(EventNotes.cut(String(repeating: "x", count: 5000)).count == 4001)
        #expect(EventNotes.plain("<p>Hello</p><a href=\"https://exam …") == "Hello\n…")
    }

    @MainActor @Test func accessIsAskedOnceAndAfterChanges() async throws {
        let reader = CountingReader(events: []), model = CalendarModel(preferences: Preferences(defaults: nil), reader: reader)
        #expect(model.access == nil)
        model.setVisible(true)
        try await eventually("answers") { model.list != nil }
        for _ in 0..<5 { model.setVisible(true) }
        await reader.set(.denied)
        model.refresh(asksAgain: true)
        try await eventually("access was taken away") { model.access == .denied && model.list == nil }
        #expect(await reader.questions == 2)
        await reader.set(.granted)
        model.setVisible(true)
        try await eventually("allowed in System Settings") { model.access == .granted }
        model.stop()
    }

    /// The plus in the real tile, read and pressed as VoiceOver does.
    @MainActor @Test(arguments: [CalendarAccess.notAsked, .writeOnly, .denied, .restricted, .granted]) func plusIsThereOnlyWithAccess(_ access: CalendarAccess) async throws {
        let reader = CountingReader(events: []), model = CalendarModel(preferences: Preferences(defaults: nil), reader: reader)
        await reader.set(access)
        model.setVisible(true)
        try await eventually("an answer") { model.access == access && (access != .granted || model.schedule(for: model.today) != nil) }
        for size in [ActivitySize.half, .full] {
            let labels = AccessibilityTree.read(CalendarView(model: model, size: size), size: CGSize(width: size == .half ? Theme.halfWidth : Theme.fullWidth, height: Theme.contentHeight)).map(\.label)
            #expect(labels.contains("New event") == (access == .granted), "\(labels)")
            let offer: String? = switch access {
            case .granted: nil
            case .notAsked: "Allow calendar access"
            case .writeOnly: "Allow full access"
            case .denied, .restricted: "Open System Settings"
            }
            if let offer { #expect(labels.contains(offer), "\(labels)") }
        }
        model.stop()
    }

    // MARK: A Google week

    private func invitation(_ title: String, _ answer: EventGuest.Answer?, _ start: Date, call: Bool = true) -> CalendarEvent {
        var event = event(title, start, start + 1800)
        event.answer = answer
        event.isDeclined = answer == .no
        event.meeting = call ? MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"]) : nil
        return event
    }

    @Test func theCallSomebodySaidYesToComesFirst() {
        let maybe = invitation("Maybe", .maybe, at(10, 10)), open = invitation("Open", EventGuest.Answer.none, at(10, 10)), yes = invitation("Yes", .yes, at(10, 9, 58))
        func offered(_ events: [CalendarEvent]) -> String? { NextEvent.startingCall(in: events, at: at(10, 10))?.title }
        #expect(offered([open, maybe, yes]) == "Yes" && offered([open, maybe]) == "Maybe" && offered([open]) == "Open")
        #expect(offered([invitation("No", .no, at(10, 10))]) == nil)
        // At the same time, focus time gives way to a meeting.
        let focus = invitation("Focus time", nil, at(10, 10), call: false)
        #expect(NextEvent.due(in: [focus, open, invitation("Sync", .yes, at(10, 10))], at: at(10, 9, 50), notice: 15)?.title == "Sync")
        #expect(NextEvent.due(in: [focus], at: at(10, 9, 50), notice: 15)?.title == "Focus time")
    }

    @Test func aWorkingLocationIsNotAnnounced() {
        var office = event("Office", at(10, 9), at(10, 17)), webinar = invitation("Webinar", nil, at(10, 10))
        (office.isFree, webinar.isFree) = (true, true)
        #expect(NextEvent.due(in: [office], at: at(10, 8, 55), notice: 15) == nil && NextEvent.upcoming(in: [office], after: at(10, 8)) == nil)
        #expect(NextEvent.startingCall(in: [office, webinar], at: at(10, 10))?.title == "Webinar")
        #expect(schedule(10, [office]).events == [office])
    }

    @Test func oneEventInTwoCalendarsShowsOnce() {
        var shared = event("Review", at(10, 9), at(10, 10)), mine = shared, other = shared
        (shared.item, shared.uid, shared.calendarID) = ("1", "x@google.com", "team")
        (mine.item, mine.uid, mine.answer) = ("2", "x@google.com", .yes)
        (other.item, other.uid) = ("3", nil)
        #expect([shared, mine, other].withoutCopies() == [mine, other])
        // The next one of the same series is another event.
        var next = mine
        (next.start, next.end) = (at(11, 9), at(11, 10))
        #expect([shared, next].withoutCopies().count == 2)
    }

    @Test func aMovedOneOfASeriesStaysItself() {
        var tuesday = event("Standup", at(10, 9), at(10, 10), repeating: true), wednesday = tuesday
        tuesday.occurrence = at(10, 9)
        (wednesday.start, wednesday.occurrence) = (at(11, 9), at(11, 9))
        // Tuesday's is moved to where Wednesday's already is.
        tuesday.start = at(11, 9)
        #expect(tuesday.id != wednesday.id)
    }

    @Test func aTimeFromAnotherZoneIsExplained() {
        var call = event("Call", at(10, 9), at(10, 10))
        func planned() -> String? { call.plannedTime(here: calendar, locale: Locale(identifier: "en_GB"))?.replacing("\u{2009}", with: "") }
        call.zone = TimeZone(identifier: "Asia/Tokyo")
        #expect(planned() == "22:00–23:00 in Tokyo")
        call.zone = TimeZone(identifier: "America/Toronto")
        #expect(planned() == nil, "The same time needs no second one")
        call.zone = .gmt
        #expect(planned() == nil)
    }

    @Test func answersAreReadAsMeant() {
        #expect(EventReader.answer(.pending, isOrganizer: false) == EventGuest.Answer.none && EventReader.answer(.unknown, isOrganizer: true) == nil)
        #expect(EventReader.answer(nil, isOrganizer: false) == nil && EventReader.answer(.tentative, isOrganizer: false) == .maybe)
        let open = invitation("Open", EventGuest.Answer.none, at(10, 10))
        #expect(open.openAnswer == "Not answered" && invitation("Yes", .yes, at(10, 10)).openAnswer == nil)
    }

    @Test func googlesOwnBlockStaysOutOfTheNotes() {
        let line = "-::~:~::~:~:~:~:~:~:~::~:~::-"
        let block = "\(line)\nJoin with Google Meet: https://meet.google.com/abc-defg-hij\n\nPlease do not edit this section.\n\(line)"
        #expect(EventNotes.plain("Agenda: budget\n\n\(block)") == "Agenda: budget" && EventNotes.plain("\(block)\nBring tea") == "Bring tea")
        #expect(EventNotes.plain(block) == "" && MeetingLink.find(in: [block])?.service == "Google Meet")
        #expect(EventNotes.plain("a \(line) b") == "a \(line) b")
    }

    @Test func eventKitEventsAreReadWhole() throws {
        // Nothing is saved, so this needs no access.
        let store = EKEventStore(), source = EKEvent(eventStore: store)
        source.calendar = EKCalendar(for: .event, eventStore: store)
        (source.title, source.startDate, source.endDate) = ("", at(10, 9), at(10, 10))
        source.timeZone = TimeZone(identifier: "Asia/Tokyo")
        source.location = "zoom.us/j/123"
        source.notes = "Join with Google Meet: https://meet.google.com/abc-defg-hij"
        let event = try #require(EventReader.event(source))
        #expect(event.title == "Untitled event" && event.meeting?.service == "Zoom" && event.zone?.identifier == "Asia/Tokyo")
        #expect(event.answer == nil && !event.isRepeating && event.occurrence == nil)
        source.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil))
        #expect(EventReader.event(source)?.isRepeating == true)
    }

    // MARK: Connecting Google

    private func accounts(_ all: (String, CalendarAccount.Kind)...) -> CalendarList {
        CalendarList(sources: all.map { CalendarSource(id: $0.0, title: $0.0, account: CalendarAccount(id: $0.0, kind: $0.1, title: $0.0), color: .red) })
    }

    @Test func theGuideFollowsWhatIsDone() {
        func step(_ access: CalendarAccess, failed: Bool = false, _ list: CalendarList? = nil, before: Set<String>? = nil) -> GoogleStep {
            .now(access: access, requestFailed: failed, list: list, before: before)
        }
        #expect(step(.notAsked) == .allow && step(.writeOnly) == .allow && step(.notAsked, failed: true) == .blocked && step(.denied) == .blocked)
        #expect(step(.granted) == .addAccount && step(.granted, accounts(("home", .iCloud))) == .addAccount)
        let google = accounts(("home", .iCloud), ("ana@gmail.com", .google))
        #expect(step(.granted, google) == .connected(google.accounts.filter { $0.kind == .google }))
        // A work address counts once it appears after the person left to add it.
        let work = accounts(("ana@work.com", .other))
        #expect(step(.granted, work) == .addAccount && step(.granted, work, before: ["ana@work.com"]) == .addAccount)
        #expect(step(.granted, work, before: []) == .connected(work.accounts))
    }

    @MainActor @Test func accountsAreWatchedWithoutCalendarInUse() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.compactOrder = []
        let model = CalendarModel(preferences: preferences, reader: SlowReader())
        model.refresh()
        #expect(!model.isWorking)
        let watching = Task { await model.watchAccounts() }
        try await eventually("reads the accounts") { model.list != nil }
        watching.cancel()
        await watching.value
        model.refresh()
        #expect(!model.isWorking, "Nothing is read once the page is closed")
    }

    @MainActor @Test func failedSaveKeepsTheText() async throws {
        let model = CalendarModel(preferences: Preferences(defaults: nil), reader: SlowReader())
        model.setVisible(true)
        model.draft = .init(text: "Lunch 1pm")
        model.saveDraft()
        try await eventually("reports the failure") { model.draft?.failure != nil }
        #expect(model.draft?.text == "Lunch 1pm")
        #expect(model.draft?.failure != nil && model.draft?.isSaving == false)
    }

    @MainActor @Test func escapeKeepsTheDraftWhileCalendarIsSaving() async throws {
        let model = CalendarModel(preferences: Preferences(defaults: MemoryDefaults()), reader: SlowReader())
        model.draft = .init(text: "Lunch 1pm")
        model.saveDraft()
        #expect(model.draft?.isSaving == true)
        #expect(model.escape())
        try #require(model.draft?.text == "Lunch 1pm")
        model.cancelDraft()
        #expect(model.draft?.text == "Lunch 1pm")
        try await eventually("reports the failure") { model.draft?.failure != nil }
        #expect(model.draft?.text == "Lunch 1pm")
        #expect(model.escape())
        #expect(model.draft == nil)
    }
}

private struct SlowReader: EventReading {
    func access() async -> CalendarAccess { .granted }
    func requestAccess() async {}
    func calendars() async -> CalendarList { CalendarList() }
    func events(in interval: DateInterval) async -> [CalendarEvent] {
        try? await Task.sleep(for: .milliseconds(25))
        return []
    }
    func add(_ event: NewEvent, to calendarID: String?) async throws { throw EventReader.Failure.noCalendar }
    func syncAccounts() async {}
}

private actor CountingReader: EventReading {
    let found: [CalendarEvent]
    init(events: [CalendarEvent]) { found = events }
    private(set) var questions = 0
    private var answer = CalendarAccess.granted
    func set(_ access: CalendarAccess) { answer = access }
    func access() -> CalendarAccess {
        questions += 1
        return answer
    }
    func requestAccess() async {}
    func calendars() async -> CalendarList {
        CalendarList(sources: [CalendarSource(id: "", title: "Home", account: CalendarAccount(id: "", kind: .mac, title: "On this Mac"), color: .red)])
    }
    func events(in interval: DateInterval) async -> [CalendarEvent] {
        found.filter { $0.start < interval.end && $0.end > interval.start }
    }
    func add(_ event: NewEvent, to calendarID: String?) async throws {}
    func syncAccounts() async {}
}
