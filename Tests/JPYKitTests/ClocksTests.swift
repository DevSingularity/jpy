import Foundation
import Testing
@testable import JPYKit

@Suite struct ClocksTests {
    private func utc(_ iso: String) -> Date {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: iso)!
    }

    @Test func computesDayOffsetsAcrossMidnightAndInternationalDateLine() {
        let la = TimeZone(identifier: "America/Los_Angeles")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let london = TimeZone(identifier: "Europe/London")!

        // 2026-10-14 15:30 UTC: LA is Oct 14 08:30, London is Oct 14 16:30, Tokyo is Oct 15 00:30 (+1).
        let instant = utc("2026-10-14T15:30:00Z")
        #expect(ClockMath.dayOffset(from: la, to: london, at: instant) == 0)
        #expect(ClockMath.dayOffset(from: la, to: tokyo, at: instant) == 1)
        #expect(ClockMath.dayOffset(from: tokyo, to: la, at: instant) == -1)

        let tokyoEntry = ClockMath.entry(timeZone: tokyo, city: "Tokyo", at: instant, localTimeZone: la, use24Hour: false)
        #expect(tokyoEntry.timeText == "12:30")
        #expect(tokyoEntry.periodText == "AM")
        #expect(tokyoEntry.dayOffset == 1)
        #expect(tokyoEntry.dayOffsetLabel == "+1")
        #expect(tokyoEntry.offsetLabel == "+16h")
        #expect(!tokyoEntry.isWorkingHours)
    }

    @Test func handlesHalfHourAndQuarterHourZoneOffsets() {
        let utcZone = TimeZone(identifier: "UTC")!
        let instant = utc("2026-10-14T06:00:00Z")

        let india = ClockMath.entry(identifier: "Asia/Kolkata", at: instant, localTimeZone: utcZone, use24Hour: true)!
        #expect(india.timeText == "11:30")
        #expect(india.periodText == nil)
        #expect(india.offsetLabel == "+5h 30m")
        #expect(india.isWorkingHours)

        let nepal = ClockMath.entry(identifier: "Asia/Kathmandu", at: instant, localTimeZone: utcZone, use24Hour: true)!
        #expect(nepal.timeText == "11:45")
        #expect(nepal.offsetLabel == "+5h 45m")
        #expect(nepal.isWorkingHours)
    }

    @Test func updatesOffsetAcrossMismatchedDSTTransitions() {
        let ny = TimeZone(identifier: "America/New_York")!
        let london = TimeZone(identifier: "Europe/London")!

        // In 2026, UK ends DST on Oct 25; US ends DST on Nov 1.
        // Before UK ends DST (Oct 24 12:00 UTC): NY EDT (-4), London BST (+1) -> diff +5h.
        let beforeUK = utc("2026-10-24T12:00:00Z")
        let beforeEntry = ClockMath.entry(timeZone: london, city: "London", at: beforeUK, localTimeZone: ny, use24Hour: true)
        #expect(beforeEntry.offsetLabel == "+5h")
        #expect(beforeEntry.timeText == "13:00")

        // Between Oct 25 and Nov 1 (Oct 27 12:00 UTC): NY EDT (-4), London GMT (0) -> diff +4h.
        let shifted = ClockMath.shiftedDate(from: utc("2026-10-24T12:00:00Z"), offsetMinutes: 3 * 24 * 60)
        let betweenEntry = ClockMath.entry(timeZone: london, city: "London", at: shifted, localTimeZone: ny, use24Hour: true)
        #expect(betweenEntry.offsetLabel == "+4h")
        #expect(betweenEntry.timeText == "12:00")
        #expect(betweenEntry.abbreviation == "GMT")

        // After US ends DST (Nov 2 12:00 UTC): NY EST (-5), London GMT (0) -> diff +5h again.
        let afterUS = utc("2026-11-02T12:00:00Z")
        let afterEntry = ClockMath.entry(timeZone: london, city: "London", at: afterUS, localTimeZone: ny, use24Hour: true)
        #expect(afterEntry.offsetLabel == "+5h")
        #expect(afterEntry.timeText == "12:00")
    }

    @Test func handlesSpringForwardAndFallBackDays() {
        let ny = TimeZone(identifier: "America/New_York")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!

        // US Spring Forward 2026 is Sunday March 8 at 02:00 EST -> 03:00 EDT (07:00 UTC).
        // 06:30 UTC is March 8 15:30 in Tokyo and March 8 01:30 in New York (same calendar day).
        let beforeSpring = utc("2026-03-08T06:30:00Z")
        let nyBefore = ClockMath.entry(timeZone: ny, city: "New York", at: beforeSpring, localTimeZone: tokyo, use24Hour: true)
        #expect(nyBefore.timeText == "01:30")
        #expect(nyBefore.offsetLabel == "-14h")
        #expect(nyBefore.dayOffset == 0)

        let afterSpring = ClockMath.shiftedDate(from: beforeSpring, offsetMinutes: 60)
        let nyAfter = ClockMath.entry(timeZone: ny, city: "New York", at: afterSpring, localTimeZone: tokyo, use24Hour: true)
        #expect(nyAfter.timeText == "03:30")
        #expect(nyAfter.offsetLabel == "-13h")
        #expect(nyAfter.dayOffset == 0)

        // US Fall Back 2026 is Sunday Nov 1 at 02:00 EDT -> 01:00 EST (06:00 UTC).
        let beforeFall = utc("2026-11-01T05:30:00Z")
        let nyFallBefore = ClockMath.entry(timeZone: ny, city: "New York", at: beforeFall, localTimeZone: tokyo, use24Hour: true)
        #expect(nyFallBefore.timeText == "01:30")
        #expect(nyFallBefore.offsetLabel == "-13h")

        let afterFall = ClockMath.shiftedDate(from: beforeFall, offsetMinutes: 60)
        let nyFallAfter = ClockMath.entry(timeZone: ny, city: "New York", at: afterFall, localTimeZone: tokyo, use24Hour: true)
        #expect(nyFallAfter.timeText == "01:30")
        #expect(nyFallAfter.offsetLabel == "-14h")
    }

    @Test func marksWorkingHoursAtExactBoundaries() {
        let utcZone = TimeZone(identifier: "UTC")!
        let beforeWork = ClockMath.entry(timeZone: utcZone, city: "UTC", at: utc("2026-10-14T08:59:00Z"), localTimeZone: utcZone, use24Hour: true)
        let atStart = ClockMath.entry(timeZone: utcZone, city: "UTC", at: utc("2026-10-14T09:00:00Z"), localTimeZone: utcZone, use24Hour: true)
        let lastMinute = ClockMath.entry(timeZone: utcZone, city: "UTC", at: utc("2026-10-14T16:59:00Z"), localTimeZone: utcZone, use24Hour: true)
        let atEnd = ClockMath.entry(timeZone: utcZone, city: "UTC", at: utc("2026-10-14T17:00:00Z"), localTimeZone: utcZone, use24Hour: true)

        #expect(!beforeWork.isWorkingHours)
        #expect(atStart.isWorkingHours)
        #expect(lastMinute.isWorkingHours)
        #expect(!atEnd.isWorkingHours)
    }

    @Test func snapsAndClampsSliderOffset() {
        #expect(ClockMath.snap(minutes: 0) == 0)
        #expect(ClockMath.snap(minutes: 7) == 0)
        #expect(ClockMath.snap(minutes: 8) == 15)
        #expect(ClockMath.snap(minutes: -22) == -15)
        #expect(ClockMath.snap(minutes: -23) == -30)
        #expect(ClockMath.snap(minutes: 5000) == 1440)
        #expect(ClockMath.snap(minutes: -5000) == -1440)

        #expect(ClockMath.offsetSummary(minutes: 0) == "Now")
        #expect(ClockMath.offsetSummary(minutes: 15) == "+15m")
        #expect(ClockMath.offsetSummary(minutes: 90) == "+1h 30m")
        #expect(ClockMath.offsetSummary(minutes: -120) == "-2h")
        #expect(ClockMath.offsetSummary(minutes: 1440) == "+24h")
    }

    @Test func computesDelayToNextMinuteBoundary() {
        let exact = Date(timeIntervalSince1970: 1_700_000_040)
        #expect(abs(ClockMath.nextMinuteDelay(from: exact) - 60) < 0.001)

        let quarterPast = Date(timeIntervalSince1970: 1_700_000_055.25)
        #expect(abs(ClockMath.nextMinuteDelay(from: quarterPast) - 44.75) < 0.001)

        let nearlyThere = Date(timeIntervalSince1970: 1_700_000_099.99)
        #expect(ClockMath.nextMinuteDelay(from: nearlyThere) >= 0.05)
    }

    @Test func searchesCitiesAliasesAndExcludesAddedZones() {
        let sfHits = ClockZones.search("san francisco", excluding: [])
        #expect(sfHits.first?.identifier == "America/Los_Angeles")

        let mumbaiHits = ClockZones.search("mumbai", excluding: [])
        #expect(mumbaiHits.first?.city == "Kolkata")
        #expect(mumbaiHits.first.flatMap { TimeZone(identifier: $0.identifier)?.secondsFromGMT() } == 19_800)

        let excluded = ClockZones.search("tokyo", excluding: ["Asia/Tokyo"])
        #expect(!excluded.contains { $0.identifier == "Asia/Tokyo" })

        let defaults = ClockZones.search("", excluding: ["America/New_York", "Europe/London"], limit: 5)
        #expect(defaults.count == 5)
        #expect(!defaults.contains { $0.identifier == "America/New_York" })
        #expect(!defaults.contains { $0.identifier == "Europe/London" })
    }

    @MainActor @Test func modelAddsRemovesResetsAndProtectsDemo() {
        let prefs = Preferences(defaults: nil)
        prefs.values.clocks = ["America/New_York", "Europe/London"]
        let fixed = utc("2026-10-14T15:30:00Z")
        let model = ClocksModel(
            preferences: prefs,
            now: { fixed },
            localTimeZone: TimeZone(identifier: "America/Los_Angeles")!,
            use24Hour: false
        )

        #expect(model.entries.count == 2)
        model.setOffset(minutes: 68)
        #expect(model.offsetMinutes == 75)
        #expect(model.isShifted)
        #expect(model.localEntry.timeText == "9:45")

        model.beginAdding()
        #expect(model.isAdding)
        model.addZone("Asia/Tokyo")
        #expect(!model.isAdding)
        #expect(prefs.values.clocks == ["America/New_York", "Europe/London", "Asia/Tokyo"])

        // Adding duplicate or invalid zone is ignored.
        model.addZone("Asia/Tokyo")
        model.addZone("Not/A_Zone")
        #expect(prefs.values.clocks.count == 3)

        model.removeZone("Europe/London")
        #expect(prefs.values.clocks == ["America/New_York", "Asia/Tokyo"])

        model.resetToNow()
        #expect(model.offsetMinutes == 0)
        #expect(!model.isShifted)

        model.loadDemo()
        model.setVisible(true)
        #expect(model.localEntry.city == "San Francisco")
        #expect(model.localEntry.timeText == "8:30")
        model.setVisible(false)
    }
}
