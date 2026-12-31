import Foundation
import Testing
@testable import JPYKit

private let english = Locale(identifier: "en_US"), british = Locale(identifier: "en_GB")
private let losAngeles = TimeZone(identifier: "America/Los_Angeles")!, newYork = TimeZone(identifier: "America/New_York")!

private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
private func day(_ year: Int, _ month: Int, _ day: Int) -> WallDay { WallDay(year, month, day)! }
/// A Wednesday.
private let today = day(2026, 10, 14)

@Suite struct CountdownDayTests {
    @Test func countsDaysNotHours() {
        // Both changes of the clocks lie in between.
        #expect(day(2027, 3, 15).number - today.number == 152)
        #expect(day(2028, 3, 1).number - day(2028, 2, 28).number == 2)
        #expect(day(1969, 12, 31).number == day(1970, 1, 1).number - 1)
        #expect(today.adding(80) == day(2027, 1, 2) && day(2027, 1, 31).adding(1, .month) == day(2027, 2, 28))
        #expect(today.weekday == 4)
        #expect(WallDay(2027, 2, 29) == nil && WallDay(2026, 13, 1) == nil)
    }

    @Test func theDayFollowsTheWallNotTheMoment() {
        let moment = utc("2026-10-14T23:30:00Z")
        #expect(WallDay(moment, in: losAngeles) == today)
        #expect(WallDay(moment, in: TimeZone(identifier: "Asia/Tokyo")!) == today.adding(1))
        #expect(WallDay(utc("2026-10-15T06:59:59Z"), in: losAngeles) == today)
        #expect(WallDay(utc("2026-10-15T07:00:00Z"), in: losAngeles) == today.adding(1))
    }

    @Test func startsWhereTheDayStarts() {
        #expect(day(2026, 11, 2).start(in: newYork).timeIntervalSince(day(2026, 11, 1).start(in: newYork)) == 25 * 3600)
        #expect(day(2027, 3, 15).start(in: newYork).timeIntervalSince(day(2027, 3, 14).start(in: newYork)) == 23 * 3600)
        // Midnight does not exist here: the clocks go from 23:59 to 1:00.
        let santiago = TimeZone(identifier: "America/Santiago")!, spring = day(2026, 9, 6)
        #expect(WallDay(spring.start(in: santiago), in: santiago) == spring)
        #expect(WallDay(spring.start(in: santiago).addingTimeInterval(-1), in: santiago) == spring.adding(-1))
    }
}

@Suite struct CountdownItemTests {
    private func item(_ target: WallDay, added: WallDay = today, repeats: Bool = false, up: Bool = false) -> CountdownItem {
        CountdownItem(title: "Trip", day: target, added: added, repeats: repeats, countsUp: up)
    }

    @Test func statusAroundTheDay() {
        let trip = item(today.adding(2))
        #expect((0...4).map { trip.status(today: today.adding($0)) } == [.until(2), .until(1), .today, .over(1), .over(2)])
        let streak = item(today, up: true)
        #expect(streak.status(today: today.adding(-1)) == .until(1))
        #expect(streak.status(today: today) == .since(day: 1) && streak.status(today: today.adding(41)) == .since(day: 42))
    }

    @Test func comesBackEveryYear() {
        let birthday = item(day(1994, 12, 3), repeats: true)
        #expect(birthday.target(today: today) == day(2026, 12, 3))
        #expect(birthday.status(today: day(2026, 12, 3)) == .today)
        #expect(birthday.target(today: day(2026, 12, 4)) == day(2027, 12, 3))
        let leap = item(day(2024, 2, 29), repeats: true)
        #expect(leap.target(today: today) == day(2027, 2, 28))
        #expect(leap.target(today: day(2027, 3, 1)) == day(2028, 2, 29))
        #expect(leap.status(today: day(2028, 2, 28)) == .until(1))
    }

    @Test func progressRunsFromTheDayItWasAdded() {
        let trip = item(today.adding(10), added: today)
        #expect(trip.progress(today: today) == 0 && trip.progress(today: today.adding(5)) == 0.5 && trip.progress(today: today.adding(10)) == 1)
        #expect(trip.progress(today: today.adding(11)) == nil)
        // The second year starts at the last birthday, not when it was typed.
        let yearly = item(day(2026, 10, 24), added: today, repeats: true)
        #expect(yearly.progress(today: day(2026, 10, 25))! < 0.01)
    }

    @Test func ordersByDateOrByHand() {
        let items = [item(today.adding(-3)), item(today.adding(-9), up: true), item(today.adding(9)), item(today)]
        var options = CountdownOptions()
        func order() -> [Int] { CountdownItem.arranged(items, today: today, options: options).map { found in items.firstIndex { $0.id == found.id }! } }
        #expect(order() == [3, 2, 1])
        options.keepsPast = true
        #expect(order() == [3, 2, 1, 0])
        options.sort = .hand
        #expect(order() == [0, 1, 2, 3])
    }

    @Test func countStyles() {
        func count(_ days: Int, _ style: CountdownOptions.Style, hours: Int? = nil) -> CountdownCount {
            CountdownCount(item(today.adding(days)), today: today, style: style, hours: hours, weekend: [1, 7])
        }
        #expect(count(12, .days).text == "12 days" && count(12, .days).short == "12d" && count(1, .days).text == "1 day")
        #expect(count(12, .weeks).text == "1 week 5 days" && count(12, .weeks).short == "1w 5d")
        #expect(count(14, .weeks).text == "2 weeks" && count(6, .weeks).text == "6 days")
        // Wednesday to Monday: Wednesday, Thursday and Friday.
        #expect(count(5, .weekdays).text == "3 weekdays" && count(12, .weekdays).text == "8 weekdays")
        #expect(count(1, .days, hours: 16).text == "16 hours" && count(1, .days, hours: 16).short == "1d")
        #expect(count(2, .days, hours: 40).text == "2 days")
        #expect(count(0, .weeks).text == "Today" && count(-1, .weekdays).text == "1 day ago")
        #expect(CountdownCount(item(today.adding(-41), up: true), today: today, style: .days, hours: nil, weekend: []).text == "Day 42")
        #expect(CountdownCount.weekdays(from: today, count: 7, weekend: [6, 7]) == 5)
    }
}

@Suite struct CountdownPhraseTests {
    private func read(_ text: String, _ locale: Locale = british) -> CountdownPhrase { CountdownPhrase(text, today: today, locale: locale) }

    @Test(arguments: [
        ("Lisbon 14 March", "Lisbon", day(2027, 3, 14)), ("14 March Lisbon", "Lisbon", day(2027, 3, 14)),
        ("Lisbon on the 14th of March", "Lisbon", day(2027, 3, 14)), ("Lisbon March 14, 2028", "Lisbon", day(2028, 3, 14)),
        ("Launch in 3 weeks", "Launch", day(2026, 11, 4)), ("Launch in a month", "Launch", day(2026, 11, 14)),
        ("Exam tomorrow", "Exam", day(2026, 10, 15)), ("Party Friday", "Party", day(2026, 10, 16)), ("Party next Wednesday", "Party", day(2026, 10, 21)),
        ("Trip 2027-03-14", "Trip", day(2027, 3, 14)), ("Trip 14/3", "Trip", day(2027, 3, 14)), ("Trip 14/3/27", "Trip", day(2027, 3, 14)),
        ("Trip 14.3.2027", "Trip", day(2027, 3, 14)), ("Flight 14 March to Rome", "Flight to Rome", day(2027, 3, 14)),
        ("Launch 14 October", "Launch", today), ("Leap party 29 Feb", "Leap party", day(2028, 2, 29)),
    ])
    func findsTheDate(text: String, title: String, expected: WallDay) {
        let phrase = read(text)
        #expect(phrase.title == title && phrase.day == expected && !phrase.repeats && !phrase.countsUp)
    }

    @Test func followsTheWayThisMacWritesDates() {
        #expect(read("Trip 3/4", english).day == day(2027, 3, 4) && read("Trip 3/4").day == day(2027, 4, 3))
        #expect(read("Urlaub 14. März", Locale(identifier: "de_DE")).day == day(2027, 3, 14))
    }

    @Test func leavesNamesAlone() {
        for text in ["Version 2", "The Friday club dinner", "May", "Trip 30 February", "Trip 13/13", "Apollo 11"] {
            #expect(read(text).day == nil, "\(text)")
            #expect(read(text).title == text)
        }
        #expect(read("14 March").title.isEmpty)
        #expect(read("").day == nil)
    }

    @Test func yearlyPastAndEmoji() {
        let birthday = read("🎂 Maya 3 Dec 1994 every year")
        #expect(birthday.title == "Maya" && birthday.emoji == "🎂" && birthday.repeats && birthday.hasYear && birthday.day == day(1994, 12, 3))
        #expect(read("Maya's birthday 3 December").repeats && read("Rent every 1 March").repeats)
        let streak = read("No sugar since 1 May")
        #expect(streak.title == "No sugar" && streak.day == day(2026, 5, 1) && streak.countsUp && !streak.repeats)
        #expect(read("Streak 41 days ago").countsUp && read("Moved in 5 June 2020").countsUp)
        #expect(read("Launch 🚀 14 March").title == "Launch 🚀")
        #expect(CountdownIcon.isEmoji("❤️") && !CountdownIcon.isEmoji("7") && !CountdownIcon.isEmoji("airplane"))
    }
}

@Suite struct CountdownDraftTests {
    private func item(_ text: String, _ change: (inout CountdownDraft) -> Void = { _ in }) -> CountdownItem? {
        var draft = CountdownDraft()
        draft.text = text
        change(&draft)
        return draft.item(today: today, locale: british)
    }

    @Test func needsANameAndADate() {
        #expect(item("Lisbon") == nil && item("14 March") == nil && item("  ") == nil)
        #expect(item("Lisbon") { $0.pickedDay = today }?.day == today)
        #expect(item("Summer trip 14 March")?.icon == "airplane" && item("🏝 Trip 14 March")?.icon == "🏝")
        #expect(item("Lisbon 14 March") { $0.pickedIcon = "heart.fill"; $0.pickedDay = day(2027, 5, 1); $0.pickedRepeats = true }?.target(today: today) == day(2027, 5, 1))
    }

    @Test func yearsOnlyWhenTheYearIsKnown() {
        #expect(item("Birthday 3 Dec 1994")?.years(today: today) == 32)
        let unknown = item("Birthday 3 Dec")
        #expect(unknown?.years(today: today) == nil && unknown?.years(today: day(2027, 12, 1)) == nil)
        // The next leap day is in 2028, but people celebrate in 2027 too.
        #expect(item("Birthday 29 Feb")?.target(today: today) == day(2027, 2, 28))
    }

    @Test func editingKeepsTheNameAndTheStart() {
        let original = CountdownItem(title: "Plan 14 March", day: today.adding(20), added: today.adding(-5), icon: "🎉", tint: .red)
        var draft = CountdownDraft(editing: original)
        #expect(draft.item(today: today) == original)
        draft.text = "Party "
        draft.pickedDay = today.adding(30)
        let changed = draft.item(today: today)
        #expect(changed?.title == "Party" && changed?.id == original.id && changed?.added == original.added && changed?.icon == "🎉")
    }
}

@Suite struct CountdownPassedTests {
    @Test func followsTheClocksAndTheWeek() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = newYork
        calendar.firstWeekday = 2
        // Noon is 13 hours into the 25 hour day.
        let sunday = TimePassed(.day, at: utc("2026-11-01T17:00:00Z"), calendar: calendar)
        #expect(abs(sunday.fraction - 13.0 / 25) < 0.0001 && sunday.left == "12 hours left")
        #expect(TimePassed(.week, at: utc("2026-11-01T17:00:00Z"), calendar: calendar).left == "Last day")
        #expect(TimePassed(.month, at: utc("2028-02-28T17:00:00Z"), calendar: calendar).left == "1 day left")
        let end = TimePassed(.year, at: utc("2027-01-01T04:59:00Z"), calendar: calendar)
        #expect(end.percent == "99%" && end.left == "Last day")
        #expect(TimePassed(.year, at: utc("2027-01-01T05:00:00Z"), calendar: calendar).percent == "0%")
    }
}

@MainActor @Suite struct CountdownModelTests {
    private final class World {
        var now = utc("2026-10-14T19:00:00Z")
        var zone = losAngeles
        let center = NotificationCenter()
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-countdown-\(UUID().uuidString)")
        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    private let world = World()

    private func make(_ preferences: Preferences? = nil) -> CountdownModel {
        CountdownModel(preferences: preferences, store: CountdownStore(directory: world.folder), now: { [world] in world.now }, zone: { [world] in world.zone }, center: world.center)
    }

    private func add(_ texts: String..., to model: CountdownModel) {
        for text in texts {
            var draft = CountdownDraft()
            draft.text = text
            #expect(model.commit(draft), "\(text)")
        }
    }

    @Test func escapeGoesOneStepBack() {
        let model = make()
        model.start()
        model.newDraft()
        #expect(!model.escape(), "Nothing on a hidden tile takes the key.")
        model.setVisible(true)
        defer { model.setVisible(false) }
        model.pageForNow = .passed
        #expect(model.escape() && model.draft == nil && model.pageForNow == .passed)
        #expect(model.escape() && model.pageForNow == nil)
        #expect(!model.escape())
    }

    @Test func countsDownToAnEvent() {
        let model = make()
        model.setVisible(true)
        defer { model.setVisible(false) }
        add("Lisbon in 3 weeks", to: model)
        model.newDraft()
        model.draft?.text = "Half ty"
        let dinner = CountdownWish(title: "🎂 Party\nfor Maya", day: today.adding(12))
        model.add(dinner)
        #expect(model.items.count == 2 && model.items[1].title == "Party for Maya" && model.items[1].icon == "🎂" && model.items[1].day == today.adding(12) && model.items[1].added == today)
        #expect(model.answer.map(model.answerTitle) == "Counting down to Party for Maya")
        #expect(model.answer.map(model.answerText)?.contains("If it moves, this date stays.") == true)
        #expect(model.escape() && model.answer == nil && model.draft?.text == "Half ty", "What was being typed is still there")

        model.add(dinner)
        #expect(model.items.count == 2 && model.answer?.isNew == false, "Once is enough")
        model.undoAnswer()
        #expect(model.items.count == 2, "What was there before stays")
        model.add(CountdownWish(title: dinner.title, day: today.adding(19), isRepeating: true))
        #expect(model.items.count == 3 && model.answer.map(model.answerText)?.contains("not the whole series") == true)
        model.undoAnswer()
        #expect(model.items.count == 2 && model.answer == nil)
        let again = make()
        again.start()
        #expect(again.items == model.items)
    }

    @Test func saysOnlyWhatMattersAboutAnEvent() throws {
        let preferences = Preferences(defaults: nil)
        let model = make(preferences)
        model.setVisible(true)
        defer { model.setVisible(false) }
        let holiday = CountdownWish(title: "Christmas Day", day: day(2026, 12, 25), canMove: false)
        preferences.values.pages = [Page(left: .countdown)]
        model.add(holiday)
        #expect(try model.answerText(#require(model.answer)) == "\(holiday.day.text(today: today, locale: .current)).")
        #expect(model.items[0].icon == "gift.fill")
        preferences.values.pages = [Page(left: .notes)]
        #expect(try model.answerText(#require(model.answer)).contains("add Countdowns to a page"))
        model.setVisible(false)
        #expect(model.answer == nil && model.items.count == 1)
    }

    @Test func anEventWritesNothingOverAFileItCannotRead() throws {
        try FileManager.default.createDirectory(at: world.folder, withIntermediateDirectories: true)
        let url = CountdownStore(directory: world.folder).url, broken = Data(#"[{"title":"Lisbon"}]"#.utf8)
        try broken.write(to: url)
        let model = make()
        model.add(CountdownWish(title: "Dinner", day: today.adding(3)))
        #expect(model.answer == nil && model.loadError != nil && model.items.isEmpty)
        #expect(try Data(contentsOf: url) == broken)
    }

    /// Dates are typed in the Gregorian calendar, so they are never shown in another one.
    @Test(arguments: ["th_TH", "fa_IR", "ar_SA", "ja_JP@calendar=japanese"]) func datesKeepTheirCalendar(locale: String) throws {
        let text = try #require(WallDay(2027, 3, 14)).text(today: #require(WallDay(2026, 10, 14)), locale: Locale(identifier: locale))
        let digits = String(text.map { character in character.wholeNumberValue.map { Character("\($0)") } ?? character })
        #expect(digits.contains("2027") && digits.contains("14"), "\(text)")
    }

    @Test func savesEveryChangeAndLoadsItAgain() {
        let model = make()
        model.start()
        add("Lisbon in 3 weeks", "🎂 Birthday 3 Dec 1994", "Paris in 5 weeks", to: model)
        model.delete(model.items[0].id)
        #expect(make().items.isEmpty)
        let again = make()
        again.start()
        #expect(again.items == model.items && again.items.map(\.title) == ["Birthday", "Paris"])
        model.undoDelete()
        #expect(model.items.map(\.title) == ["Lisbon", "Birthday", "Paris"] && model.deleted == nil)
        again.retry()
        #expect(again.items == model.items)
    }

    @Test func undoGoesBackThroughEveryDelete() {
        let model = make()
        model.start()
        add("Lisbon in 3 weeks", "Oslo in 4 weeks", "Paris in 5 weeks", to: model)
        let before = model.items
        model.delete(before[1].id)
        model.delete(before[0].id)
        model.undoDelete()
        #expect(model.items == [before[0], before[2]])
        model.undoDelete()
        #expect(model.items == before && model.deleted == nil)
    }

    @Test func neverWritesOverAFileItCannotRead() throws {
        try FileManager.default.createDirectory(at: world.folder, withIntermediateDirectories: true)
        let url = CountdownStore(directory: world.folder).url, broken = Data(#"[{"title":"Lisbon"}]"#.utf8)
        try broken.write(to: url)
        let model = make()
        model.start()
        #expect(model.loadError != nil)
        var draft = CountdownDraft()
        draft.text = "Rome tomorrow"
        #expect(!model.commit(draft))
        model.stop()
        #expect(try Data(contentsOf: url) == broken)
        try Data(#"[{"title":"Lisbon","day":"2027-03-14","tint":"pink"}]"#.utf8).write(to: url)
        model.retry()
        #expect(model.loadError == nil && model.items.first?.day == day(2027, 3, 14) && model.items.first?.tint == .yellow)
    }

    @Test func aFailedSaveIsShownAndTriedAgain() throws {
        // A file where the folder should be.
        try Data().write(to: world.folder)
        let model = make()
        model.setVisible(true)
        add("Lisbon in 3 weeks", to: model)
        #expect(model.saveError != nil && model.items.count == 1)
        try FileManager.default.removeItem(at: world.folder)
        model.setVisible(false)
        #expect(model.saveError == nil && CountdownStore(directory: world.folder).load() == .items(model.items))
    }

    @Test func midnightTravelAndSleepMoveTheCount() {
        let model = make()
        model.setVisible(true)
        add("Lisbon in 3 weeks", to: model)
        #expect(model.count(model.items[0]).text == "21 days")
        world.now = utc("2026-10-15T07:00:00Z")
        world.center.post(name: .NSCalendarDayChanged, object: nil)
        #expect(model.count(model.items[0]).text == "20 days")
        // Asleep for a week.
        world.now = utc("2026-10-22T18:00:00Z")
        world.center.post(name: .NSCalendarDayChanged, object: nil)
        #expect(model.count(model.items[0]).text == "13 days")
        world.zone = TimeZone(identifier: "Asia/Tokyo")!
        world.center.post(name: .NSSystemTimeZoneDidChange, object: nil)
        #expect(model.count(model.items[0]).text == "12 days" && model.items[0].day == day(2026, 11, 4))
        model.setVisible(false)
    }

    @Test func lastDayCountsHoursAcrossAClockChange() {
        world.zone = newYork
        world.now = utc("2026-11-01T04:00:00Z") // Midnight, with 25 hours to go.
        let model = make()
        model.setVisible(true)
        add("Exam tomorrow", to: model)
        #expect(model.count(model.items[0]).text == "25 hours" && model.compact?.text == "1d")
        model.options.hoursOnLastDay = false
        #expect(model.count(model.items[0]).text == "1 day")
        model.setVisible(false)
    }

    @Test func everyOptionReachesTheClosedNotch() {
        let model = make()
        #expect(model.compact == nil)
        model.start()
        add("Trip in 12 days", "🎉 Launch in 30 days", "Streak since 3 September", to: model)
        #expect(model.compact?.symbol == "airplane" && model.compact?.text == "12d" && model.compact?.leading == nil)
        model.options.style = .weeks
        #expect(model.compact?.text == "1w 5d")
        model.options.closed = .item(model.items[1].id)
        #expect(model.compact?.leading == "🎉" && model.compact?.text == "4w 2d")
        model.delete(model.items[1].id)
        #expect(model.compact?.text == "1w 5d")
        model.options.closed = .year
        #expect(model.compact?.text == "78%" && model.compact?.progress != nil)
        model.options.closed = .next
        model.move(model.items[0].id, by: 1)
        #expect(model.options.sort == .hand && model.compact?.text == "Day 42")
        model.options.sort = .date
        #expect(model.compact?.text == "1w 5d")
    }

    @Test func movingKeepsWhatIsHidden() {
        let model = make()
        model.start()
        add("A in 3 days", "B in 2 days", "C in 1 day", to: model)
        world.now = world.now.addingTimeInterval(2 * 86_400)
        model.setVisible(true)
        #expect(model.shown.map(\.title) == ["B", "A"])
        model.move(model.shown[1].id, by: -1)
        #expect(model.shown.map(\.title) == ["A", "B"] && model.items.count == 3)
        model.move(model.shown[0].id, by: -1)
        #expect(model.shown.map(\.title) == ["A", "B"])
        model.options.keepsPast = true
        #expect(model.shown.map(\.title) == ["A", "B", "C"])
        model.setVisible(false)
    }

    @Test func worksOnlyWhileSomethingShowsIt() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.compactOrder = []
        preferences.values.countdownOptions.remindsDayBefore = false
        let model = make(preferences)
        model.start()
        #expect(!model.isFollowingDays && !model.isTicking)
        preferences.values.setShowsWhileClosed(.countdown, true)
        try await eventually("closed notch follows days") { model.isFollowingDays }
        #expect(!model.isTicking)
        model.setVisible(true)
        #expect(model.isTicking)
        model.setVisible(false)
        #expect(model.isFollowingDays && !model.isTicking)
        preferences.values.setShowsWhileClosed(.countdown, false)
        try await eventually("nothing shows it") { !model.isFollowingDays }
        model.setVisible(true)
        model.stop()
        #expect(!model.isFollowingDays && !model.isTicking)
    }

    @Test func saysItOnceInTheMorning() async throws {
        world.now = utc("2026-10-14T18:00:00Z") // 11:00 there
        let model = make()
        var heard: [HUDEvent] = []
        model.warn = { heard.append($0) }
        add("Lisbon tomorrow", "Rent tomorrow", "Later in 3 days", to: model)
        model.start()
        #expect(model.isFollowingDays && !model.isTicking)
        model.remind()
        #expect(heard.map(\.text) == ["Tomorrow +1"] && heard[0].leading == "Lisbon")
        world.now += 86_400
        model.remind()
        #expect(heard.map(\.text) == ["Tomorrow +1", "Today +1"])
        world.now += 86_400
        model.remind()
        #expect(heard.last?.text == "Tomorrow" && heard.last?.leading == "Later")
        model.stop()
        #expect(!model.isFollowingDays)
    }

    @Test func remindersWaitForNine() {
        func next(_ now: String, said: String? = nil) -> Date {
            CountdownReminder.next(after: utc(now), said: said.map { WallDay(utc($0), in: losAngeles).number }, in: losAngeles)
        }
        #expect(next("2026-10-14T10:00:00Z") == utc("2026-10-14T16:00:00Z"))
        #expect(next("2026-10-14T19:00:00Z") == utc("2026-10-14T19:00:00Z"))
        #expect(next("2026-10-14T19:00:00Z", said: "2026-10-14T16:00:00Z") == utc("2026-10-15T16:00:00Z"))
        // The clocks go back in between.
        #expect(next("2026-10-31T19:00:00Z", said: "2026-10-31T16:00:00Z") == utc("2026-11-01T17:00:00Z"))
        let today = day(2026, 10, 14)
        #expect(CountdownReminder.event(for: [], today: today) == nil)
        #expect(CountdownReminder.event(for: [CountdownItem(title: "Run", day: today, added: today, countsUp: true)], today: today) == nil)
        let birthday = CountdownItem(title: "Maya", day: day(1994, 10, 15), added: today, repeats: true, icon: "🎂")
        #expect(CountdownReminder.event(for: [birthday], today: today)?.leading == "🎂 Maya")
    }

    @Test func aHalfTypedDateSurvivesClosing() {
        let model = make()
        model.setVisible(true)
        model.newDraft()
        model.draft?.text = "Lisb"
        model.pageForNow = .passed
        model.setVisible(false)
        #expect(model.draft?.text == "Lisb" && model.page == .dates)
        model.draft?.text = ""
        model.setVisible(false)
        #expect(model.draft == nil)
        model.newDraft()
        model.draft?.text = "Lisbon tomorrow"
        model.commitDraft()
        #expect(model.draft == nil && model.items.count == 1)
    }

    @Test func oldAndPartialOptionsStillLoad() {
        #expect(Preferences.decode(Data(#"{"countdownOptions":{}}"#.utf8)).countdownOptions == CountdownOptions())
        #expect(Preferences.decode(Data(#"{"focusMinutes":30}"#.utf8)).countdownOptions == CountdownOptions())
        let partial = Preferences.decode(Data(#"{"countdownOptions":{"style":"weeks","closed":"what is this"}}"#.utf8)).countdownOptions
        #expect(partial.style == .weeks && partial.closed == .next && partial.hoursOnLastDay)
        var values = PreferenceValues()
        values.countdownOptions = CountdownOptions(style: .weekdays, hoursOnLastDay: false, sort: .hand, keepsPast: true, page: .passed, closed: .item(UUID()))
        #expect(Preferences.decode(Preferences.encode(values)) == values)
    }

    @Test func demoTouchesNothing() {
        let model = make()
        model.loadDemo()
        model.start()
        model.setVisible(true)
        model.delete(model.items[0].id)
        #expect(!model.isTicking && !model.isFollowingDays && !FileManager.default.fileExists(atPath: CountdownStore(directory: world.folder).url.path))
    }
}
