import Foundation
import Testing
@testable import JPYKit

private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

@MainActor @Suite struct TimerOneMoveTests {
    private func make() -> TimerModel { TimerModel(preferences: Preferences(defaults: nil), defaults: nil) }

    @Test func aLengthStartsWithOnePress() {
        let model = make()
        model.startTimer(minutes: 15)
        #expect(model.countdown.isRunning && model.countdown.secondsLeft(at: Date()) == 900 && model.countdown.session == nil)
        model.cancelTimer()
        model.startFocus(FocusPreset(name: "Deep", focus: 50, rest: 10))
        #expect(model.countdown.session == .focus(minutes: 50) && model.breakMinutes == 10)
        model.cancelTimer()
    }

    @Test func fiveMoreMinutesInEveryState() {
        let now = utc("2026-10-14T15:30:00Z")
        func more(_ phase: Countdown.Phase) -> Countdown {
            var countdown = Countdown(duration: 600, phase: phase)
            countdown.extend(by: 300, at: now)
            return countdown
        }
        #expect(more(.running(end: now + 60)).phase == .running(end: now + 360))
        #expect(more(.paused(remaining: 60)).phase == .paused(remaining: 360))
        #expect(more(.finished(at: now - 20)).phase == .running(end: now + 300))
        #expect(more(.idle).phase == .idle && more(.running(end: now + 60)).duration == 600, "Next time it is as long as before")
        #expect(more(.running(end: now + Double(Countdown.longest))).remaining(at: now) == Double(Countdown.longest))
    }

    @Test func aRoundInTheLogDoesNotCountTwice() {
        let model = make()
        model.showDemoEnd(of: .focus(minutes: 25))
        model.extendTimer()
        #expect(!model.canExtend && !model.countdown.isRunning)
        model.showDemoEnd(of: .rest(minutes: 5))
        model.extendTimer()
        #expect(model.countdown.isRunning && model.countdown.session == .rest(minutes: 5) && !model.announcesEnd)
        model.cancelTimer()
    }

    @Test func roundsCountUpToTheLongBreak() {
        let model = make()
        #expect(model.roundName == "Round 1 of 4")
        model.loadDemo()
        #expect(model.roundName == "Round 4 of 4")
        model.preferences.values.timerOptions.longBreakEvery = 0
        #expect(model.roundName == nil)
    }
}

@Suite struct WeatherAdviceTests {
    private let us = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE")

    /// From eight in the morning, one value per hour from nine on.
    private func report(_ feels: [Double?], _ chances: [Int?], codes: [Int?]? = nil, now: Double = 20, at start: Date = utc("2026-10-14T08:00:00Z")) -> Forecast {
        Forecast(timezone: "GMT", utcOffsetSeconds: 0, current: .init(time: start.timeIntervalSince1970, temperature: now, apparentTemperature: now, weatherCode: 1, isDay: 1),
                 hourly: .init(time: feels.indices.map { start.timeIntervalSince1970 + Double($0 + 1) * 3600 }, temperature: feels, weatherCode: codes ?? feels.map { _ in 1 }, isDay: feels.map { _ in 1 },
                               precipitationProbability: chances, apparentTemperature: feels),
                 daily: .init(low: [], high: []))
    }

    private func sentence(_ report: Forecast, at date: Date = utc("2026-10-14T08:10:00Z"), isShort: Bool = false, _ locale: Locale? = nil) -> String? {
        report.advice(at: date, jacketBelow: 15)?.sentence(isShort: isShort, locale: locale ?? us, in: report).replacing("\u{202F}", with: " ")
    }

    @Test func saysWhatToTakeAndFromWhen() {
        #expect(sentence(report([20, 21, 22], [0, 10, 39])) == "No jacket or umbrella")
        // A chance at eleven is for the hour from ten.
        #expect(sentence(report([20, 21, 22], [0, 10, 40])) == "Umbrella from 10 AM")
        #expect(sentence(report([20, 21, 14], [0, 60, 40]), german) == "Umbrella from 09:00, jacket from 11:00" || sentence(report([20, 21, 14], [0, 60, 40]), german) == "Umbrella from 09 Uhr, jacket from 11 Uhr")
        #expect(sentence(report([20, 21, 14], [0, 60, 40]), isShort: true) == "Umbrella from 9 AM, jacket")
        #expect(sentence(report([10, 9, 8], [80, 60, 40], now: 11)) == "Umbrella and jacket")
        #expect(sentence(report([10, 9, 8], [0, 0, 0], now: 11)) == "Jacket")
        #expect(sentence(report([10, 9, 8], [0, 60, 0], now: 11)) == "Jacket, umbrella from 9 AM")
    }

    private func sentence(_ report: Forecast, _ locale: Locale) -> String? { sentence(report, isShort: false, locale) }

    @Test func snowNightsAndMissingReadings() {
        #expect(report([20, 20], [90, 90], codes: [73, 75]).umbrella(at: utc("2026-10-14T08:10:00Z")) == nil, "Snow")
        let evening = utc("2026-10-14T21:00:00Z"), night = report([18, 17, 16, 12, 11, 10], [0, 0, 0, 90, 90, 90], at: evening)
        #expect(sentence(night, at: evening) == "No jacket or umbrella", "Cold and wet only after midnight")
        #expect(sentence(night, at: utc("2026-10-15T00:30:00Z")) == "Umbrella, jacket from 1 AM", "Out right now")
        var old = report([10], [90])
        old.hourly.apparentTemperature = nil
        #expect(old.advice(at: utc("2026-10-14T08:10:00Z"), jacketBelow: 15) == nil && old.umbrella(at: utc("2026-10-14T08:10:00Z")) != nil)
        old.hourly.precipitationProbability = [nil]
        #expect(old.umbrella(at: utc("2026-10-14T08:10:00Z")) == nil)
    }

    @Test func raining() {
        var wet = report([20], [0])
        wet.current.rain = 0.4
        #expect(sentence(wet) == "Umbrella")
    }

    /// Showers are not in the reading for rain, and the page names them right above.
    @Test(arguments: [(51, "Umbrella"), (80, "Umbrella"), (95, "Umbrella"), (3, "No jacket or umbrella"), (73, "No jacket or umbrella")])
    func followsTheWeatherThePageNames(code: Int, text: String) {
        var showers = report([20], [10])
        (showers.current.weatherCode, showers.current.rain) = (code, 0)
        #expect(sentence(showers) == text)
    }

    /// 14.6 is shown as 15, which is not colder than 15.
    @Test func aJacketFollowsTheNumbersShown() {
        let date = utc("2026-10-14T08:10:00Z"), mild = report([14.6], [0], now: 14.6), cool = report([14.4], [0], now: 14.4)
        #expect(mild.advice(at: date, jacketBelow: 15)?.jacket == nil && cool.advice(at: date, jacketBelow: 15)?.jacket != nil)
        #expect(cool.advice(at: date, jacketBelow: 15, unit: .fahrenheit)?.jacket != nil, "58 is colder than 59")
        #expect(report([14.8], [0], now: 14.8).advice(at: date, jacketBelow: 15, unit: .fahrenheit)?.jacket == nil, "Shown as 59")
    }

    /// The page says "Rain starts in 50 min." next to it.
    @Test func rainWithinTheHourCountsWhateverTheChanceSays() {
        var soon = report([20, 21], [10, 10])
        soon.current.rain = 0
        let start = soon.current.time
        soon.rain = .init(time: [start + 1800, start + 3600], rain: [0, 0.3])
        #expect(sentence(soon) == "Umbrella")
        soon.rain?.rain = [0, 0]
        #expect(sentence(soon) == "No jacket or umbrella")
    }

    @MainActor @Test func theClosedNotchShowsTheUmbrella() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values.compactOrder = [.weather]
        #expect(services.weather.compact?.symbol == "cloud.sun.fill")
        services.weather.selectPlace(services.weather.places[1])
        #expect(services.weather.compact?.symbol == "umbrella.fill" && services.weather.compact?.spokenText.hasSuffix("take an umbrella") == true)
    }
}

@MainActor @Suite struct TimeSuggestionTests {
    private let home = ClockPlace(zone: "America/Los_Angeles"), york = ClockPlace(zone: "America/New_York"), tokyo = ClockPlace(zone: "Asia/Tokyo")
    private var calendar: Calendar { var calendar = Calendar(identifier: .gregorian); calendar.locale = Locale(identifier: "en_US"); return calendar }

    private func times(_ them: ClockPlace, from now: String, busy: [DateInterval] = []) -> [DateInterval] {
        TimeSuggestion.times(home: home, them: them, now: utc(now), busy: busy, calendar: calendar)
    }

    private func span(_ from: String, _ to: String) -> DateInterval { DateInterval(start: utc(from), end: utc(to)) }

    /// Both work from nine to two in Los Angeles.
    @Test func startsNowAndSkipsTheWeekend() {
        // Thursday, 10:20.
        #expect(times(york, from: "2026-10-15T17:20:00Z") == [span("2026-10-15T17:30:00Z", "2026-10-15T21:00:00Z"), span("2026-10-16T16:00:00Z", "2026-10-16T21:00:00Z"), span("2026-10-19T16:00:00Z", "2026-10-19T21:00:00Z")])
    }

    @Test func fitsAroundWhatIsPlanned() {
        let busy = [span("2026-10-14T16:00:00Z", "2026-10-14T16:50:00Z"), span("2026-10-14T18:00:00Z", "2026-10-14T18:30:00Z"), span("2026-10-14T18:10:00Z", "2026-10-14T18:20:00Z"),
                    span("2026-10-14T18:50:00Z", "2026-10-14T19:00:00Z"), span("2026-10-15T00:00:00Z", "2026-10-16T00:00:00Z")]
        let found = times(york, from: "2026-10-14T15:00:00Z", busy: busy)
        #expect(found.prefix(2) == [span("2026-10-14T17:00:00Z", "2026-10-14T18:00:00Z"), span("2026-10-14T19:00:00Z", "2026-10-14T21:00:00Z")], "The longest two of the day")
        #expect(found.dropFirst(2).first?.start == utc("2026-10-16T16:00:00Z"), "A full day is left out")
        #expect(!found.contains { time in busy.contains { $0.intersection(with: time).map { $0.duration > 0 } ?? false } })
    }

    /// Friday afternoon in Los Angeles is Saturday in Tokyo.
    @Test func theirWeekendCountsToo() {
        let zone = tokyo.timeZone
        let found = times(tokyo, from: "2026-10-16T15:00:00Z")
        #expect(!found.isEmpty && found.allSatisfy { !["Sat", "Sun"].contains(ClockFormat(uses24Hour: true, locale: Locale(identifier: "en_US")).weekday($0.start, in: zone)) })
    }

    private func model() -> ClocksModel {
        let preferences = Preferences(defaults: nil)
        preferences.values.clocksOptions.places = [york]
        return ClocksModel(preferences: preferences, now: { utc("2026-10-14T15:30:00Z") }, localTimeZone: home.timeZone, use24Hour: false)
    }

    @Test func markedTimesAreReadyToSend() async throws {
        let model = model()
        await model.suggestTimes()
        #expect(model.free.blocks.count == 3 && model.targetDate == model.free.blocks[0].start)
        #expect(model.suggestion?.hasSuffix("Your calendar was not checked") == true)
        #expect(model.share?.text.split(separator: "\n").count == 4)
        model.clearTimes()
        #expect(model.free.blocks.isEmpty && model.suggestion == nil)
        model.busy = { [DateInterval(start: $0.start, duration: 86_400)] }
        await model.suggestTimes()
        #expect(model.suggestion?.hasSuffix("around your calendar") == true && model.free.blocks.first.map { $0.start >= utc("2026-10-15T15:30:00Z") } == true)
        model.clearTimes()
        model.suggest(around: [DateInterval(start: utc("2026-10-14T00:00:00Z"), duration: 40 * 86_400)])
        #expect(model.free.blocks.isEmpty && model.suggestion?.hasPrefix("No time") == true)
    }

    @Test func whatIsMarkedByHandStays() async {
        let model = model()
        model.toggleFreeHour()
        let marked = model.free
        await model.suggestTimes()
        #expect(model.free == marked)
    }
}
