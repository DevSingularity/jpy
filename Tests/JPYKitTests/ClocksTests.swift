import AppKit
import Testing
@testable import JPYKit

private let kolkata = TimeZone(identifier: "Asia/Kolkata")!
private let newYork = TimeZone(identifier: "America/New_York")!
private let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
private let twelve = ClockFormat(uses24Hour: false, locale: Locale(identifier: "en_US"))
private let mumbai = ClockPlace(zone: "Asia/Kolkata", city: "Mumbai")
private let nyc = ClockPlace(zone: "America/New_York")

private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
private func plan(_ home: ClockPlace, _ them: ClockPlace, _ date: String) -> DayPlan {
    DayPlan(window: ClockMath.day(of: utc(date), in: home.timeZone), home: home, them: them)
}

@Suite struct ClocksMathTests {
    private func entry(_ zone: String, _ date: String, from local: TimeZone) -> ClockEntry {
        ClockMath.entry(for: ClockPlace(zone: zone), at: utc(date), localTimeZone: local, format: twelve)
    }

    @Test func halfHourAndQuarterHourZones() {
        let india = entry("Asia/Kolkata", "2026-10-14T06:00:00Z", from: .gmt)
        #expect(india.spokenTime == "11:30 AM" && india.offsetLabel == "+5h 30m" && india.isWorkingHours)
        let nepal = entry("Asia/Kathmandu", "2026-10-14T06:00:00Z", from: .gmt)
        #expect(nepal.spokenTime == "11:45 AM" && nepal.offsetLabel == "+5h 45m")
        let chatham = entry("Pacific/Chatham", "2026-10-14T06:00:00Z", from: kolkata)
        #expect(chatham.spokenTime == "7:45 PM" && chatham.offsetLabel == "+8h 15m")
    }

    @Test func acrossMidnightAndTheDateLine() {
        let tokyo = entry("Asia/Tokyo", "2026-10-14T15:30:00Z", from: losAngeles)
        #expect(tokyo.spokenTime == "12:30 AM" && tokyo.otherDay == "Thu")
        #expect(entry("Europe/London", "2026-10-14T15:30:00Z", from: losAngeles).otherDay == nil)
        // 25 hours apart: Sunday night in Pago Pago is already Tuesday on Kiritimati.
        let pago = TimeZone(identifier: "Pacific/Pago_Pago")!, line = TimeZone(identifier: "Pacific/Kiritimati")!
        let date = utc("2026-10-12T10:30:00Z")
        #expect(ClockMath.dayOffset(from: pago, to: line, at: date) == 2)
        #expect(ClockMath.dayOffset(from: line, to: pago, at: date) == -2)
        #expect(entry("Pacific/Kiritimati", "2026-10-12T10:30:00Z", from: pago).otherDay == "Tue")
    }

    @Test func snapsToQuarterHoursInsideTheDay() {
        for (zone, date, hours) in [(kolkata, "2026-10-14T06:00:00Z", 24.0), (newYork, "2026-11-01T12:00:00Z", 25), (newYork, "2026-03-08T12:00:00Z", 23)] {
            let day = ClockMath.day(of: utc(date), in: zone)
            #expect(day.duration == hours * 3600)
            #expect(ClockMath.snap(day.start.addingTimeInterval(8 * 60), in: day) == day.start.addingTimeInterval(900))
            #expect(ClockMath.snap(day.start.addingTimeInterval(7 * 60), in: day) == day.start)
            #expect(ClockMath.snap(day.end.addingTimeInterval(999), in: day) == day.end.addingTimeInterval(-900))
        }
    }

    @Test func delayEndsExactlyOnTheMinute() {
        #expect(ClockMath.nextMinuteDelay(from: Date(timeIntervalSince1970: 1_700_000_040)) == 60)
        #expect(ClockMath.nextMinuteDelay(from: Date(timeIntervalSince1970: 1_700_000_055.25)) == 44.75)
    }

    @Test func formatsTimesAndDays() {
        #expect(twelve.time(minute: 0) == "12:00 AM" && twelve.time(minute: 750) == "12:30 PM")
        #expect(ClockFormat(uses24Hour: true).time(minute: 5) == "00:05")
        let now = utc("2026-10-14T20:00:00Z") // Already Thursday in India.
        #expect(twelve.relativeDay(now, in: kolkata, now: now) == "Today")
        #expect(twelve.relativeDay(now.addingTimeInterval(86_400), in: kolkata, now: now) == "Tomorrow")
        #expect(twelve.relativeDay(now.addingTimeInterval(2 * 86_400), in: kolkata, now: now) == "Sat, Oct 17")
        let repeated = DateInterval(start: utc("2026-11-01T05:30:00Z"), duration: 3600)
        #expect(twelve.range(repeated, in: newYork) == "1:30 AM EDT to 1:30 AM EST")
    }
}

@Suite struct ClocksPlannerTests {
    private func sentence(_ home: ClockPlace, _ them: ClockPlace, _ date: String) -> String {
        plan(home, them, date).sentence(home: home.timeZone, format: twelve)
    }

    @Test func saysHowTheDaysOverlap() {
        #expect(sentence(mumbai, nyc, "2026-10-14T06:00:00Z") == "Their workday overlaps your 6:30 PM to 11:00 PM")
        // An hour later once New York is back on standard time.
        #expect(sentence(mumbai, nyc, "2026-11-04T06:00:00Z") == "Their workday overlaps your 7:30 PM to 11:00 PM")
        #expect(sentence(nyc, ClockPlace(zone: "Europe/London"), "2026-10-14T12:00:00Z") == "You both work 9:00 AM to 12:00 PM your time")
        #expect(sentence(mumbai, ClockPlace(zone: "Asia/Kathmandu"), "2026-10-14T06:00:00Z") == "You both work 9:00 AM to 4:45 PM your time")
        let retired = ClockPlace(zone: "Asia/Kolkata", city: "Delhi", hours: .off)
        #expect(sentence(retired, retired, "2026-10-14T06:00:00Z") == "Both awake 7:00 AM to 11:00 PM your time")
    }

    @Test func overlapHoldsOnTheDayTheClocksChange() {
        let fall = plan(nyc, mumbai, "2026-11-01T12:00:00Z")
        #expect(fall.window.duration == 25 * 3600)
        for spans in [fall.yours, fall.theirs] {
            #expect(spans.first?.interval.start == fall.window.start && spans.last?.interval.end == fall.window.end)
            #expect(zip(spans, spans.dropFirst()).allSatisfy { $0.interval.end == $1.interval.start })
        }
        let work = fall.yours.first { $0.part == .work }!.interval
        #expect(twelve.range(work, in: newYork) == "9:00 AM to 5:00 PM")
        let spring = plan(nyc, mumbai, "2026-03-08T12:00:00Z")
        #expect(spring.window.duration == 23 * 3600)
        #expect(twelve.range(spring.yours.first { $0.part == .work }!.interval, in: newYork) == "9:00 AM to 5:00 PM")
    }

    @Test func theDateLineKeepsTheSameHoursADayApart() {
        let honolulu = ClockPlace(zone: "Pacific/Honolulu"), line = ClockPlace(zone: "Pacific/Kiritimati")
        #expect(sentence(honolulu, line, "2026-12-15T12:00:00Z") == "You both work 9:00 AM to 5:00 PM your time")
        let window = plan(honolulu, line, "2026-12-15T12:00:00Z").window
        #expect(DayPlan.midnights(in: window, zone: line.timeZone).isEmpty)
        #expect(DayPlan.midnights(in: window, zone: newYork) == [window.start.addingTimeInterval(19 * 3600)])
    }

    @Test func workingHoursMayRunPastMidnight() {
        let night = WorkingHours(start: 22 * 60, end: 6 * 60)
        #expect(night.contains(minute: 23 * 60) && night.contains(minute: 0) && !night.contains(minute: 6 * 60))
        #expect(!WorkingHours.off.contains(minute: 0))
        #expect(WorkingHours().contains(minute: 540) && !WorkingHours().contains(minute: 1020))
    }

    @Test func freeBlocksMergeAndGoAway() {
        let start = utc("2026-10-14T06:00:00Z")
        func block(_ from: Double, _ to: Double) -> DateInterval { DateInterval(start: start.addingTimeInterval(from * 3600), end: start.addingTimeInterval(to * 3600)) }
        var free = FreeTime()
        free.add(block(5, 6)); free.add(block(0, 1)); free.add(block(0.5, 2)); free.add(block(3, 3))
        #expect(free.blocks == [block(0, 2), block(5, 6)])
        #expect(free.block(at: start.addingTimeInterval(2 * 3600)) == nil)
        free.dropPast(now: start.addingTimeInterval(2 * 3600))
        #expect(free.blocks == [block(5, 6)])
        free.remove(block(5, 6))
        #expect(free.blocks.isEmpty)
    }

    @Test func textFitsAChatAndKeepsPrivateNamesPrivate() {
        var client = nyc
        client.name = "Difficult client"
        let block = DateInterval(start: utc("2026-10-15T02:00:00Z"), duration: 5400)
        var share = ClockShare(home: mumbai, them: client, moment: block.start, blocks: [block], format: twelve)
        #expect(share.text == "I'm free:\nThu, Oct 15: 7:30 AM to 9:00 AM in Mumbai, 10:00 PM to 11:30 PM (Wed, Oct 14) in New York")
        share.blocks = []
        #expect(share.text == "Thu, Oct 15: 7:30 AM in Mumbai, 10:00 PM (Wed, Oct 14) in New York")
        share.them = mumbai
        #expect(share.text == "Thu, Oct 15: 7:30 AM in Mumbai")
    }
}

@Suite struct ClocksShiftTests {
    private func headsUp(_ home: ClockPlace, _ them: ClockPlace, _ now: String) -> String? {
        ClockShift.upcoming(from: home.timeZone, to: them.timeZone, after: utc(now))?.sentence(them: them, home: home.timeZone, format: twelve)
    }

    @Test func warnsWithinThreeWeeks() {
        #expect(headsUp(mumbai, nyc, "2026-10-20T06:00:00Z") == "New York goes back 1 hour on Sun, Nov 1. Then it is 10h 30m behind.")
        #expect(headsUp(mumbai, nyc, "2026-10-01T06:00:00Z") == nil)
        #expect(headsUp(nyc, mumbai, "2026-10-20T06:00:00Z") == "Your clock goes back 1 hour on Sun, Nov 1. Then Mumbai is 10h 30m ahead.")
        #expect(headsUp(mumbai, nyc, "2027-03-01T06:00:00Z") == "New York goes forward 1 hour on Sun, Mar 14. Then it is 9h 30m behind.")
        #expect(headsUp(mumbai, ClockPlace(zone: "Australia/Lord_Howe"), "2026-09-20T06:00:00Z") == "Lord Howe goes forward 30m on Sun, Oct 4. Then it is 5h 30m ahead.")
    }

    @Test func staysQuietWhenTheGapDoesNotChange() {
        #expect(headsUp(ClockPlace(zone: "America/Los_Angeles"), nyc, "2026-10-20T06:00:00Z") == nil)
        #expect(headsUp(ClockPlace(zone: "Europe/Paris"), ClockPlace(zone: "Europe/London"), "2026-10-20T06:00:00Z") == nil)
        #expect(headsUp(mumbai, ClockPlace(zone: "Asia/Tokyo"), "2026-10-20T06:00:00Z") == nil)
    }

    @Test func theFirstOfTwoChangesWins() {
        #expect(headsUp(nyc, ClockPlace(zone: "Europe/London"), "2026-10-20T06:00:00Z") == "London goes back 1 hour on Sun, Oct 25. Then it is 4h ahead.")
    }
}

@Suite struct ClocksSearchTests {
    @Test func keepsTheCityThatWasTyped() {
        for (query, city, zone) in [("mumbai", "Mumbai", "Asia/Kolkata"), ("Kolkata", "Kolkata", "Asia/Kolkata"), ("bangalore", "Mumbai", "Asia/Kolkata"),
                                    ("san francisco", "San Francisco", "America/Los_Angeles"), ("sao paulo", "São Paulo", "America/Sao_Paulo"),
                                    ("zurich", "Zürich", "Europe/Zurich"), ("kathm", "Kathmandu", "Asia/Kathmandu"), ("chatham", "Chatham", "Pacific/Chatham")] {
            let hit = ClockZones.search(query, excluding: []).first
            #expect(hit?.identifier == zone, "\(query)")
            if query != "bangalore" { #expect(hit?.city == city) }
        }
        #expect(ClockZones.search("india", excluding: []).allSatisfy { $0.identifier == "Asia/Kolkata" })
        #expect(ClockZones.search("nowhere at all", excluding: []).isEmpty)
    }

    @Test func leavesOutOnlyTheSameCity() {
        let hits = ClockZones.search("", excluding: [mumbai.id], limit: 50)
        #expect(!hits.contains { $0.city == "Mumbai" } && hits.contains { $0.city == "Delhi" })
    }

    @Test func everyListedZoneExists() {
        #expect(CityGroup.all.filter { TimeZone(identifier: $0.zone) == nil }.map(\.zone) == [])
        let ids = CityGroup.all.flatMap { group in group.cities.map { "\(group.zone)/\($0)" } }
        #expect(Set(ids).count == ids.count)
    }
}

@MainActor @Suite struct ClocksModelTests {
    private func make(_ places: [ClockPlace] = [nyc, mumbai], local: TimeZone = losAngeles, now: String = "2026-10-14T15:30:00Z") -> (ClocksModel, Preferences) {
        let preferences = Preferences(defaults: nil)
        preferences.values.clocksOptions.places = places
        let date = utc(now)
        return (ClocksModel(preferences: preferences, now: { date }, localTimeZone: local, use24Hour: false), preferences)
    }

    @Test func oldAndPartialOptionsStillLoad() {
        // Saved before Clocks had options.
        let old = Preferences.decode(Data(#"{"clocks":["Asia/Calcutta","Europe/London"],"clocksOptions":{}}"#.utf8))
        #expect(old.clocksOptions == ClocksOptions())
        #expect(old.clocks == ["Asia/Calcutta", "Europe/London"])
        // Saved by a version that knew fewer fields.
        let partial = Preferences.decode(Data(#"{"clocksOptions":{"timeFormat":"twentyFour","homeHours":{"start":600},"places":[{"zone":"Asia/Kolkata","city":"Mumbai"}]}}"#.utf8))
        #expect(partial.clocksOptions.places == [mumbai])
        #expect(partial.clocksOptions.homeHours == WorkingHours(start: 600, end: 1020))
        #expect(partial.clocksOptions.timeFormat == .twentyFour && partial.clocksOptions.closedLeft == .automatic)
        var values = PreferenceValues()
        values.clocksOptions.places = [ClockPlace(zone: "Asia/Kolkata", city: "Mumbai", name: "Mum", label: "MUM", hours: .off)]
        values.clocksOptions.closedLeft = .you
        values.clocksOptions.closedRight = .place(mumbai.id)
        #expect(Preferences.decode(Preferences.encode(values)) == values)
    }

    @Test func startsFromTheClocksPeopleAlreadyHad() {
        let preferences = Preferences(defaults: nil)
        preferences.values.clocks = ["Asia/Calcutta", "Not/A_Zone", "Europe/London"]
        let model = ClocksModel(preferences: preferences, now: Date.init, localTimeZone: losAngeles)
        #expect(model.places.map(\.city) == ["Kolkata", "London"])
        model.remove(model.places[0].id)
        #expect(model.places.map(\.city) == ["London"])
        model.add(mumbai)
        model.add(mumbai)
        model.add(ClockPlace(zone: "Asia/Kolkata", city: "Delhi", name: "Client"))
        model.move(mumbai.id, by: -1)
        #expect(model.entries.map(\.name) == ["Mumbai", "London", "Client"])
        model.places.forEach { model.remove($0.id) }
        #expect(model.places.isEmpty && model.compact == nil && model.share == nil)
    }

    @Test func closedNotchFollowsEveryOption() {
        let (model, _) = make()
        #expect(model.compact?.leading == "NYC 11:30" && model.compact?.text == "MUM 9:00")
        model.options.closedLeft = .nothing
        #expect(model.compact?.leading == nil && model.compact?.text == "NYC 11:30")
        model.options.closedLeft = .place(mumbai.id)
        #expect(model.compact?.leading == "MUM 9:00" && model.compact?.text == "NYC 11:30")
        var renamed = mumbai
        renamed.name = "Mum"
        renamed.label = "M"
        model.update(renamed)
        model.options.closedShowsPeriod = true
        model.options.closedRight = .you
        model.options.homeLabel = "HOME"
        #expect(model.compact?.leading == "M 9:00 PM" && model.compact?.text == "HOME 8:30 AM")
        model.options.timeFormat = .twentyFour
        #expect(model.compact?.leading == "M 21:00" && model.localEntry.spokenTime == "08:30")
        // A removed clock makes room for the next one.
        model.remove(mumbai.id)
        #expect(model.compact?.leading == "NYC 11:30")
        model.pick(model.now.addingTimeInterval(7200))
        #expect(model.compact?.leading == "NYC 11:30")
        model.options.closedLeft = .nothing
        model.options.closedRight = .nothing
        #expect(model.compact == nil)
    }

    @Test func shortLabels() {
        #expect(ClockPlace(zone: "Asia/Kolkata", city: "Delhi").closedLabel == "DEL")
        #expect(ClockPlace(zone: "America/Los_Angeles", city: "San Francisco").closedLabel == "SF")
        #expect(ClockPlace(zone: "Asia/Kolkata", city: "Delhi", name: "Client", label: "  ").closedLabel == "CLI")
        #expect(ClockLabel.clean("Grandma") == "Grand")
    }

    @Test func oneSliderMovesBothSides() {
        let (model, _) = make()
        model.pick(model.now.addingTimeInterval(68 * 60))
        #expect(model.localEntry.spokenTime == "9:45 AM" && model.entries.map(\.spokenTime) == ["12:45 PM", "10:15 PM"])
        #expect(model.dayLabel == "Today" && !model.canGoBack)
        model.stepDay(-1)
        #expect(model.dayLabel == "Today")
        model.stepDay(1)
        #expect(model.dayLabel == "Tomorrow" && model.localEntry.spokenTime == "9:45 AM" && model.canGoBack)
        // Same wall time after the clocks change, one hour further apart from India.
        model.stepDay(20)
        #expect(model.dayLabel.contains("4"))
        #expect(model.localEntry.spokenTime == "9:45 AM" && model.entries[1].spokenTime == "11:15 PM")
        model.resetToNow()
        #expect(!model.isShifted && model.localEntry.spokenTime == "8:30 AM")
        model.step(byMinutes: -9 * 60)
        #expect(model.localEntry.spokenTime == "12:00 AM")
        model.step(byMinutes: 24 * 60)
        #expect(model.dayLabel == "Tomorrow")
    }

    @Test func drawingSnapsAndAClickRemoves() {
        let (model, _) = make()
        let start = model.day.start
        model.drawFree(from: start.addingTimeInterval(10 * 3600 + 400), to: start.addingTimeInterval(9 * 3600 - 300))
        #expect(model.draft == DateInterval(start: start.addingTimeInterval(9 * 3600), end: start.addingTimeInterval(10 * 3600)))
        model.finishDrawing()
        #expect(model.draft == nil && model.spokenBlock?.duration == 3600)
        model.removeFree(at: start.addingTimeInterval(8 * 3600))
        #expect(model.free.blocks.count == 1)
        model.removeFree(at: start.addingTimeInterval(9.5 * 3600))
        #expect(model.free.blocks.isEmpty && model.spokenBlock == nil)
        model.drawFree(from: start, to: start.addingTimeInterval(60))
        model.finishDrawing()
        #expect(model.free.blocks.isEmpty)
        model.toggleFreeHour()
        #expect(model.free.blocks.map(\.duration) == [3600])
        model.toggleFreeHour()
        #expect(model.free.blocks.isEmpty)
    }

    @Test func copiesTextAndPicture() {
        let (model, _) = make()
        let pasteboard = NSPasteboard(name: .init("jpy-clocks-tests-\(UUID())"))
        defer { pasteboard.releaseGlobally() }
        model.copyText(to: pasteboard)
        #expect(pasteboard.string(forType: .string) == model.share?.text && model.copied == .text)
        model.toggleFreeHour()
        model.copyPicture(to: pasteboard)
        let picture = pasteboard.data(forType: .png).flatMap(NSBitmapImageRep.init)
        #expect(picture?.pixelsWide == 1120 && model.copied == .picture)
    }

    @Test func plannerComparesWithTheChosenPerson() {
        let (model, _) = make()
        #expect(model.them == nyc && model.fullView == .planner)
        model.options.plannerPlace = mumbai.id
        #expect(model.them == mumbai)
        model.remove(mumbai.id)
        #expect(model.them == nyc)
        model.options.fullView = .list
        #expect(model.fullView == .list)
        model.fullViewForNow = .planner
        model.setVisible(false)
        #expect(model.fullView == .list)
    }

    @Test func ticksOnlyWhileSomethingShowsIt() async throws {
        let (model, preferences) = make()
        preferences.values.compactOrder = [.timer]
        model.start()
        #expect(!model.isTicking)
        preferences.values.setShowsWhileClosed(.clocks, true)
        try await eventually("closed notch starts the clock") { model.isTicking }
        model.setVisible(true)
        preferences.values.setShowsWhileClosed(.clocks, false)
        model.setVisible(false)
        try await eventually("nothing shows it") { !model.isTicking }
        model.setVisible(true)
        #expect(model.isTicking)
        model.stop()
        #expect(!model.isTicking)
    }

    @Test func movesOnWhenTheMinuteEnds() async throws {
        let preferences = Preferences(defaults: nil)
        let began = Date(), base = utc("2026-10-14T15:30:59Z").addingTimeInterval(0.8)
        let model = ClocksModel(preferences: preferences, now: { base.addingTimeInterval(Date().timeIntervalSince(began)) }, localTimeZone: losAngeles, use24Hour: false)
        model.setVisible(true)
        #expect(model.localEntry.timeText == "8:30")
        try await eventually("the next minute") { model.localEntry.timeText == "8:31" }
        model.setVisible(false)
    }

    @Test func demoIsFixedAndNeverTicks() {
        let (model, _) = make()
        model.loadDemo()
        model.setVisible(true)
        model.start()
        #expect(!model.isTicking && model.localEntry.spokenTime == "8:30 AM" && model.home.city == "San Francisco")
    }
}
