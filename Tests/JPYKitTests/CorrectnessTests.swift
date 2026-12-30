import Foundation
import Testing
@testable import JPYKit

private let us = Locale(identifier: "en_US")
private let german = Locale(identifier: "de_DE")

@Suite struct CalculatorCorrectnessTests {
    private func value(_ text: String, _ locale: Locale = us) -> Double? {
        guard case .success(let value) = Calculator.evaluate(text, locale: locale) else { return nil }
        return NSDecimalNumber(decimal: value).doubleValue
    }

    @Test(arguments: [("0.5^300", 4.909e-91), ("1.67^-101", 3.2036e-23), ("0.84^-392", 4.81415e29), ("1/30940000000000000000000.123456789012345", 3.23206e-23)])
    func smallPowersStaySmall(_ text: String, _ expected: Double) throws {
        #expect(abs(try #require(value(text)) / expected - 1) < 1e-3)
    }

    @Test func saysWhenAResultIsTooSmall() {
        #expect(Calculator.evaluate("0.1^200", locale: us) == .failure(.tooSmall))
        #expect(Calculator.evaluate("0.1^90*0.1^90", locale: us) == .failure(.tooSmall))
        #expect(value("0^5") == 0 && value("0*3") == 0)
    }

    @Test func aLeadingZeroIsNotGrouped() {
        #expect(value("0.125*2", german) == 0.25)
        #expect(value("1.125*2", german) == 2250)
        #expect(value("0,125*2") == nil)
    }

    @Test func readsIndianGrouping() {
        #expect(value("1,00,000+5") == 100_005)
        #expect(value("12,34,56,789+0") == 123_456_789)
        #expect(value("1,00,00+5") == nil && value("1,00+5") == nil && value("100,00,000+5") == nil)
    }

    @Test func aDateIsNotASubtraction() {
        #expect(!Calculator.looksLikeASum("2026-03-14"))
        #expect(Calculator.looksLikeASum("2026-3"))
    }

    @Test func textThatOnlyLooksLikeASumIsStillSearched() {
        #expect(QuickMatcher.fileWords("x86") == ["x86"])
        #expect(QuickMatcher.fileWords("2*3") == nil)
        #expect(QuickMatcher.fileWords("1/0") == nil)
    }
}

@Suite struct AnswerCorrectnessTests {
    private let time = TimeAnswer(now: ISO8601DateFormatter().date(from: "2026-03-11T09:30:00Z")!, zone: .gmt, locale: Locale(identifier: "en_GB"))

    @Test(arguments: [
        ("5'10\" in cm", "177.8 cm"), ("5’10” in cm", "177.8 cm"), ("5' 10 to cm", "177.8 cm"), ("5 ft 10 in in cm", "177.8 cm"), ("5 feet 10.5 inches in m", "1.7907 m"),
        ("1 gallon in cups", "16 cup"), ("1 pint in cups", "2 cup"), ("1 cup in tbsp", "16 tbsp"),
        ("1 week in hours", "168 hr"), ("1 day in min", "1,440 min"), ("48 hours in days", "2 days"),
    ])
    func converts(_ text: String, _ expected: String) { #expect(UnitConversion.answer(text, locale: us)?.result == expected) }

    @Test(arguments: [
        ("days until 25 december 26", "289 days"), ("days until 25 dec", "289 days"), ("days until sept 1st", "174 days"),
        ("days until 29 february", "720 days"), ("days until 2025-03-11", "365 days ago"), ("days until 10 march 2026", "1 day ago"),
    ])
    func countsDays(_ text: String, _ expected: String) { #expect(time.answer(text)?.result == expected) }

    @Test func wordsThatStartLikeAMonthAreNotDates() {
        for text in ["marathon 5", "5 decision", "5 junk", "5 december 9", "5x december", "9223372036854775807-01-01", "26-12-25", "0000-01-01"] {
            #expect(time.answer("days until \(text)") == nil, "\(text)")
        }
    }

    @Test func timerReadsACommaFraction() {
        #expect(QuickAction.seconds("1,5 hours") == 5400)
        #expect(QuickAction.seconds("1,000 seconds") == nil)
    }
}

@Suite struct PhraseCorrectnessTests {
    private let today = WallDay(2026, 3, 11)!

    @Test func onlyADayOfAMonthRepeatsEachYear() {
        for text in ["Gym every friday", "Gym every tomorrow"] {
            let phrase = CountdownPhrase(text, today: today, locale: us)
            #expect(phrase.title == "Gym" && phrase.day != nil && !phrase.repeats, "\(text)")
        }
        #expect(CountdownPhrase("Tax every 5 May", today: today, locale: us).repeats)
        #expect(CountdownPhrase("Tax every 5/20", today: today, locale: us).repeats)
    }

    @Test func aHugeDayIsNoDate() {
        #expect(WallDay(2026, 5, .max) == nil)
        #expect(CountdownPhrase("Trip may 9223372036854775807", today: today, locale: us).day == nil)
        #expect(QuickEntry(now: today.start(in: .gmt), calendar: Calendar(identifier: .gregorian)).parse("Trip may 9223372036854775807").due == nil)
    }

    @Test(arguments: [Calendar.Identifier.islamicUmmAlQura, .hebrew, .buddhist, .persian])
    func typedMonthsAreGregorian(_ identifier: Calendar.Identifier) {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = .gmt
        let draft = QuickEntry(now: today.start(in: .gmt), calendar: calendar).parse("Pay 5 may")
        #expect(draft.due == .day(WallDay(2026, 5, 5)!.start(in: .gmt)))
    }
}

@Suite struct ScriptCorrectnessTests {
    @Test func hugeLengthsAreRefused() {
        #expect(Pace.parse("9223372036854775807:00") == nil)
        #expect(Pace.parse("1:04:00") == 3840)
    }

    @Test func aRuleAtTheTopIsNotFrontMatter() {
        #expect(ScriptImport.markdown("---\nHello all.\n\nWelcome.\n---\nBye.") == "Hello all.\n\nWelcome.\nBye.")
        #expect(ScriptImport.markdown("---\ntitle: Launch\ntags:\n  - one\n- two\n---\nHello.") == "Hello.")
    }

    @Test func codeWithinALineIsNotAFence() {
        #expect(ScriptImport.markdown("```Say this``` now\nand this") == "Say this now\nand this")
        #expect(ScriptImport.markdown("```swift\nlet a\n```") == "let a")
    }

    @Test func wordsAreCountedAsTheyAreLaidOut() {
        for text in ["é你好世界 \n\u{2014}\n ", "\u{0}well-known 你好世界   \n   你好世界"] {
            #expect(ScriptLayout.make(text, width: 480, fontSize: 28).words == ScriptText.words(in: text).count)
        }
    }
}

@Suite struct DeviceAndWindowCorrectnessTests {
    @Test func aMicrophoneIsNotAPhone() {
        #expect(DeviceProfile.kind(minorType: "Microphone", services: "") == .other)
        #expect(DeviceProfile.kind(minorType: "Phone", services: "") == .phone)
    }

    /// A terminal rounds its size, so it never matches the target exactly.
    @Test func aWindowThatIsAlreadyInPlaceIsNotRefused() {
        let usable = CGRect(x: 0, y: 25, width: 1440, height: 875), half = CGRect(x: 0, y: 25, width: 720, height: 875)
        let rounded = CGRect(x: 0, y: 25, width: 714, height: 868), elsewhere = CGRect(x: 300, y: 200, width: 714, height: 600)
        #expect(!WindowGeometry.isRefused(half, before: rounded, after: rounded, usable: usable))
        #expect(!WindowGeometry.isRefused(half, before: elsewhere, after: rounded, usable: usable))
        #expect(WindowGeometry.isRefused(half, before: elsewhere, after: elsewhere, usable: usable))
        #expect(WindowGeometry.isRefused(half, before: rounded, after: rounded, usable: nil))
    }
}

@Suite struct JSONFileCorrectnessTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-json-\(UUID().uuidString)")

    @Test func aFileThatCannotBeReadIsKept() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = JSONFile<[Int]>(url: folder.appending(path: "a.json"))
        try file.save([1, 2])
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.url.path)
        #expect(file.load() == nil)
        try file.save([3])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
    }

    @Test func twoDamagedFilesInOneSecondAreBothKept() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = JSONFile<[Int]>(url: folder.appending(path: "a.json"))
        for text in ["one", "two", "three"] {
            try Data(text.utf8).write(to: file.url)
            #expect(file.load() == nil)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
    }
}

@Suite struct TypedDateTests {
    @Test func eventsTasksAndCountdownsAgreeOnDaysInMay() throws {
        var random = Seeded(state: 21)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = try #require(WallDay(2026, 3, 11))
        let now = today.start(in: calendar.timeZone)
        let entry = QuickEntry(now: now, calendar: calendar)
        for _ in 0..<12 {
            let day = Int.random(in: 1...31, using: &random)
            let expected = try #require(WallDay(2026, 5, day))
            let phrase = "Lunch \(day) May"
            #expect(CountdownPhrase(phrase, today: today, locale: us).day == expected)
            #expect(entry.parse(phrase).due == .day(expected.start(in: calendar.timeZone)))
            let event = QuickAdd.parse("\(phrase) 2026", on: now, now: now, calendar: calendar)
            #expect(event?.start == expected.start(in: calendar.timeZone))
        }
    }
}
