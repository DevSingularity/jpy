import Foundation
import Testing
@testable import JPYKit

/// Seconds this thread worked, so a busy Mac does not make a quick parser look slow.
private func work(_ body: () throws -> Void) rethrows -> Double {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try body()
    return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
}

private let us = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE")

/// What people type, copy, drop and receive, mixed at random. The same mix on every run.
@Suite struct HostileInputTests {
    private static let pieces = [
        "<a href=\"", "<br>", "<", ">", "</a>", "\"", "&amp;", "-::~", "::-", "https://", "http://", "zoom.us/j/1", "://", "@", "…", "\n", "\r\n", " ", " ", " ", "\t", "\u{0}",
        "\u{1B}[31m", "\u{1B}", "\u{202E}", "\u{FEFF}", "e\u{301}", "\u{301}", "👩‍👩‍👧", "京都", "٣", "９", "½", "0", "1", "12", "31", "2026", "2027-02-29", "99999999999999999999",
        "9223372036854775807", "-9223372036854775808", "1e999", "nan", "inf", "-", "/", ":", ".", ",", "'", "am", "pm", "at ", "in ", "to ", "of ", "every ", "since ", "next ", "%", "(", ")", "^", "*", "=",
        "{date}", "{clipboard}", "{", "}", "[", "]", "`", "\\", "#", "|", "$(x)", "tomorrow", "May", "friday", "days until ", "time in ", "tokyo", "km", "h", "m", "timer ", "translate ", " in german", "usd", "€", "qr ", "event ", "task ", "rgb(", "hsl(",
    ]

    private static func text(_ random: inout Seeded) -> String {
        (0..<Int.random(in: 1...12, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
    }

    @Test func anythingTypedOrCopiedIsReadOrLeftAlone() throws {
        var random = Seeded(state: 7)
        let today = try #require(WallDay(2026, 3, 11)), calendar = Calendar.gregorian(in: .gmt), now = today.start(in: .gmt)
        let entry = QuickEntry(now: now, calendar: calendar)
        for _ in 0..<250 {
            let text = Self.text(&random)
            for locale in [us, german] {
                if case .success(let value) = Calculator.evaluate(text, locale: locale) { _ = Calculator.format(value, locale: locale) }
                _ = UnitConversion.answer(text + " in " + text, locale: locale)
                _ = TimeAnswer(now: now, zone: .gmt, locale: locale).answer(text)
                if let day = CountdownPhrase(text, today: today, locale: locale).day {
                    #expect(try JSONDecoder().decode([WallDay].self, from: JSONEncoder().encode([day])) == [day], "\(text) would make the saved list unreadable")
                    _ = (day.start(in: .gmt), day.number, day.weekday)
                }
            }
            if case .timer(let seconds, let name, _)? = QuickAction.parse(text, now: now) { #expect((1...Countdown.longest).contains(seconds) && (name?.count ?? 0) <= RoundName.limit) }
            if let due = entry.parse(text).due { _ = due.label(at: now, calendar: calendar) }
            if let event = QuickAdd.parse(text, on: now, now: now, calendar: calendar) { #expect(event.end >= event.start && !event.title.isEmpty) }
            if let color = ClipboardColor(text) { _ = (color.hex, color.rgb, color.hsl) }
            _ = (Pace.parse(text), PullScope(text).search, AppVersion(text), VolumeChange(typed: text), ScriptText.words(in: text), PortProgram.port(in: text), Password.length(in: text), RateTable(Data(text.utf8), loaded: now), CurrencyQuestion(text + " usd in eur"), ScriptImport.markdown(text), ReleaseFeed.plain(text))
        }
    }

    @Test func nothingFromOutsideChoosesWhereALinkGoes() throws {
        var random = Seeded(state: 11)
        let search = QuickLink(name: "Find", keyword: "f", address: "https://example.com/find?q={query}")
        for _ in 0..<250 {
            let text = Self.text(&random)
            let found = try #require(search.url(for: text))
            #expect(found.scheme == "https" && found.host() == "example.com" && found.user() == nil && found.fragment() == nil)
            #expect(FeedbackIssue(kind: .bug, text: text, details: []).url.absoluteString.hasPrefix(FeedbackIssue.page + "?"))
            for link in EventNotes.linked(EventNotes.plain(text)).runs.compactMap(\.link) { #expect(["https", "http", "mailto"].contains(link.scheme?.lowercased())) }
            if let call = MeetingLink.find(in: [text]) { #expect(call.url.scheme?.lowercased() == "https") }
            if let link = ScriptOutput(text: text, status: .exited(0)).firstLink { #expect(["https", "http"].contains(link.scheme)) }
            if let address = ShelfPasteboard.webURL(text) { #expect(["https", "http"].contains(address.scheme?.lowercased())) }
            #expect(URL(string: "jpy://open/clocks" + text).flatMap(ActivityID.init(link:)) == nil)
        }
        for address in ["file:///etc/hosts", "javascript:alert(1)", "data:text/html,x", " FILE:///etc/hosts", "https:///x", "https://"] {
            #expect(QuickLink(name: "a", address: address).url(for: "b") == nil, "\(address)")
        }
    }

    // MARK: Long input

    /// Whoever sends an invitation writes its notes, and they are worked out while the event is drawn.
    @Test(arguments: ["<a href=\"\"", "<a href=\"\">", "<a ", "<a", "</", " ", " \n", "-::~~::-", "&lt;"])
    func notesOfAnyShapeAreReadAtOnce(_ piece: String) {
        let notes = EventNotes.cut("<br>x" + String(repeating: piece, count: 4000) + "y")
        #expect(work { _ = EventNotes.plain(notes) } < 0.2)
    }

    @Test func aLinkInsideLinksEndsSomewhere() {
        let wrap = "https://a.safelinks.protection.outlook.com/?url=https://www.google.com/url?q=", call = "https://zoom.us/j/1"
        #expect(MeetingLink.find(in: [wrap + call])?.url.absoluteString == call)
        let endless = String(repeating: wrap, count: 300) + call
        #expect(work { _ = MeetingLink.find(in: [endless]) } < 0.5)
        #expect(MeetingLink.find(in: [endless]) == nil)
    }

    @Test func aLongLineIsReadAtOnce() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(work { _ = QuickAdd.parse("Lunch" + String(repeating: " ,", count: 3000) + " z tomorrow", on: now, now: now, calendar: .current) } < 0.3)
        #expect(work { _ = ScriptText.tokens(in: String(repeating: "[pause] and ", count: 20_000) as NSString) } < 0.8, "every word looked at every cue")
        #expect(work { _ = ScriptLayout.make(String(repeating: "[pause] and ", count: 20_000), width: 500, fontSize: 24) } < 2)
        #expect(work { _ = ScriptText.heading("# a" + String(repeating: " ", count: 20_000) + "b") } < 0.2)
        #expect(work { _ = ScriptImport.markdown(String(repeating: "*a", count: 100_000)) } < 0.5)
    }

    /// Search answers while the text is there, so a page pasted by mistake must not hold up the Mac.
    @Test func aPagePastedInSearchIsAnsweredAtOnce() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let matcher = QuickMatcher(apps: ["Mail", "Safari"].map { AppCandidate(AppEntry(name: $0, path: "/Applications/\($0).app")) }, snippets: [], links: [], files: [],
                                   usage: QuickUsage(), options: QuickOptions(), hasCommands: true, acting: Set(ActivityID.allCases), place: { _ in .window }, now: now)
        for piece in ["word ", "1 ", "4711\n", " ,", "event ", "in ", "12:", "a"] {
            let time = work { _ = matcher.sections(for: "event " + String(repeating: piece, count: 20_000 / piece.count)) }
            // A busy Mac runs this on its slow cores.
            #expect(time < 1.5, "\(piece)")
        }
    }

    // MARK: Files that are not what they look like

    /// A pipe has no end to read to, and a link is as small as its own name.
    @Test func anOddFileIsRefusedInsteadOfRead() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let large = folder.appending(path: "large.bin"), link = folder.appending(path: "link.txt")
        #expect(FileManager.default.createFile(atPath: large.path, contents: nil))
        try FileHandle(forWritingTo: large).truncate(atOffset: UInt64(ScriptImport.sizeLimit) + 1)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: large)
        #expect(throws: ScriptImport.Failure.tooLarge) { try ScriptImport.script(from: link) }

        let pipe = folder.appending(path: "pipe.txt")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        let reading = Task.detached { () -> ScriptImport.Failure? in
            do { _ = try ScriptImport.script(from: pipe); return nil } catch { return error as? ScriptImport.Failure }
        }
        let limit = Task {
            try await Task.sleep(for: .seconds(5))
            // Lets a reader that waits on the pipe go, so the test ends either way.
            close(open(pipe.path, O_WRONLY | O_NONBLOCK))
        }
        #expect(await reading.value == .notText)
        limit.cancel()
    }

    // MARK: Presentations

    private static func slides(_ ids: Int = 1, notes: String = "Hello", before: String = "") -> [String: String] {
        ["ppt/presentation.xml": before + "<p:p xmlns:p=\"p\" xmlns:r=\"r\">" + String(repeating: "<p:sldId id=\"1\" r:id=\"rId1\"/>", count: ids) + "</p:p>",
         "ppt/_rels/presentation.xml.rels": "<R><Relationship Id=\"rId1\" Type=\"x/slide\" Target=\"slides/a.xml\"/></R>",
         "ppt/slides/_rels/a.xml.rels": "<R><Relationship Id=\"rId1\" Type=\"x/notesSlide\" Target=\"../notes/a.xml\"/></R>",
         "ppt/notes/a.xml": "<p:n xmlns:p=\"p\" xmlns:a=\"a\"><p:sp><p:ph type=\"body\"/><a:p><a:t>\(notes)</a:t></a:p></p:sp></p:n>"]
    }

    private static func read(_ files: [String: String]) throws -> String { try SlideNotes.script { files[$0].map { Data($0.utf8) } } }

    /// Each name stands for ten of the one before, so a file of a few lines unpacks to gigabytes.
    @Test func aPresentationCannotGrowWithoutEnd() throws {
        #expect(try Self.read(Self.slides()) == "# Slide 1\nHello")
        let names = "<!DOCTYPE p [<!ENTITY a \"ha\"><!ENTITY b \"&a;&a;\">]>"
        #expect(throws: SlideNotes.Failure.damaged) { try Self.read(Self.slides(before: names)) }
        #expect(throws: SlideNotes.Failure.damaged) { try Self.read(["ppt/presentation.xml": String(repeating: "<a>", count: 5000) + String(repeating: "</a>", count: 5000)]) }
        #expect(throws: ScriptImport.Failure.tooLarge) { try Self.read(Self.slides(100, notes: String(repeating: "x", count: 100_000))) }
    }

    // MARK: Numbers

    /// A number no clock or calendar has. As seconds or minutes it does not fit in an integer, which ends the app.
    @Test func numbersBeyondAnyCalendarAreLeftOut() throws {
        let now = Date(timeIntervalSince1970: 1_000), address = try #require(URL(string: "https://api.github.com"))
        for headers in [["Retry-After": "1e300"], ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1e300"]] {
            let response = try #require(HTTPURLResponse(url: address, statusCode: 429, httpVersion: nil, headerFields: headers))
            #expect(try #require(GitHubPulls.rateReset(response, now: now)) <= now + 86_400)
        }
        #expect(AgentLimit(usedPercent: 100, resetEpoch: 1e300) == nil)
        #expect(AgentLimit(usedPercent: 100, resetEpoch: 1_800_000_000) != nil)
        #expect(AgentTurn(.answered(1e300), at: now).start == now)
        // Read before jpy refused them, and kept for the next start.
        var state = AgentLogState()
        (state.lastReadSize, state.lastModified) = (1, now)
        state.codexLimits = .init(date: now, limits: AgentLimits(fiveHour: AgentLimit(remaining: 0, resetsAt: Date(timeIntervalSince1970: 1e300))))
        #expect(throws: (any Error).self) { try AgentTokenStore.decode(AgentTokenStore.encode([.codex: [1: state]], since: now)) }
        for month in [0, 13, Int.max] { #expect(WallDay(2026, month, 1) == nil, "\(month)") }
    }

    @Test func aBackupWithAnImpossibleNumberIsNotOpened() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-break-\(UUID().uuidString)"), defaults = MemoryDefaults()
        defaults.set(Data(#"{"colors":[{"red":0.5,"green":1,"blue":0}]}"#.utf8), forKey: ColorPicker.key)
        #expect(throws: Never.self) { try AppBackup(AppBackup(folder: folder, defaults: defaults).data) }
        for (key, value) in [(ColorPicker.key, #"{"colors":[{"red":1e300,"green":1,"blue":0}]}"#), (TimerModel.focusKey, #"{"rounds":9223372036854775807}"#)] {
            let hostile = MemoryDefaults()
            hostile.set(Data(value.utf8), forKey: key)
            #expect(throws: AppBackup.Failure.notABackup) { try AppBackup(AppBackup(folder: folder, defaults: hostile).data) }
        }
    }

    /// Swaps numbers in real answers for ones no service should send.
    @Test func answersWithOddNumbersAreUsedOrRefused() throws {
        let odd = ["-1", "0", "1e300", "-1e300", "9223372036854775807", "null", "\"x\"", "[]", "{}", "true"]
        let forecast = """
        {"timezone":"Europe/Oslo","utc_offset_seconds":3600,"current":{"time":1704072600,"temperature_2m":11.4,"apparent_temperature":9.1,"weather_code":2,"is_day":0,"wind_speed_10m":18.2,"rain":0,"relative_humidity_2m":80,"uv_index":1},
        "hourly":{"time":[1704074400,1704078000,1704081600],"temperature_2m":[11,10,9],"apparent_temperature":[9,8,7],"weather_code":[2,61,0],"is_day":[0,0,0],"precipitation_probability":[10,50,60]},
        "daily":{"time":[1704067200,1704153600],"temperature_2m_min":[7,5],"temperature_2m_max":[16,14],"weather_code":[1,2],"sunrise":[1704095000,1704181000],"sunset":[1704120000,1704206000]},"minutely_15":{"time":[1704073500,1704074400],"rain":[0,0.4]}}
        """
        let codex = #"{"timestamp":"2026-03-11T10:00:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"cached_input_tokens":20,"output_tokens":30}},"rate_limits":{"primary":{"used_percent":40,"window_minutes":300,"resets_at":1773230000}}}}"#
        let done = #"{"timestamp":"2026-03-11T10:00:00.000Z","type":"event_msg","payload":{"type":"task_complete","duration_ms":61000}}"#
        let claude = #"{"type":"assistant","timestamp":"2026-03-11T10:00:00.000Z","cwd":"/tmp","requestId":"r","message":{"id":"m","usage":{"input_tokens":5,"cache_creation_input_tokens":6,"output_tokens":7}}}"#
        let bluetooth = #"{"SPBluetoothDataType":[{"controller_properties":{"controller_state":"attrib_on"},"device_connected":[{"Mouse":{"device_address":"AA:BB:CC:DD:EE:FF","device_batteryLevelMain":87}}]}]}"#
        var random = Seeded(state: 3)
        func swapped(_ json: String) -> Data {
            let numbers = json.matches(of: #/("\:|[\[,])(-?\d+(?:\.\d+)?)/#)
            var json = json
            let picked = Set((0..<Int.random(in: 1...3, using: &random)).map { _ in Int.random(in: numbers.indices, using: &random) })
            for (index, match) in numbers.enumerated().reversed() where picked.contains(index) { json.replaceSubrange(match.2.startIndex..<match.2.endIndex, with: odd.randomElement(using: &random)!) }
            return Data(json.utf8)
        }
        let parser = AgentLogParser(), now = Date(timeIntervalSince1970: 1_704_072_700)
        var readable = 0
        for _ in 0..<200 {
            if let report = try? JSONDecoder().decode(Forecast.self, from: swapped(forecast)) {
                readable += 1
                for hour in report.nextHours(after: now, count: 6) { _ = (report.hourLabel(for: hour.time, locale: us), TemperatureUnit.fahrenheit.format(hour.temperature, locale: us)) }
                _ = (report.days(from: now, count: 7), report.rainChance(at: now), report.rainChange(at: now)?.sentence, report.advice(at: now, jacketBelow: 15)?.sentence(isShort: false, locale: us, in: report))
            }
            for line in [codex, done] {
                switch parser.parse(swapped(line), tool: .codex) {
                case .codexUsage(_, let total, _, let limits):
                    _ = total?.countedTokens
                    if let limit = limits?.fiveHour { #expect(limit.resetsAt.timeIntervalSince1970 < 1e12) }
                case .turn(let mark, let date):
                    var run = AgentRun(id: "a", source: .codex, turn: AgentTurn(mark, at: date), lastWrite: date)
                    run.helperWrite = date + 30
                    #expect(run.status(at: date + 40).hasPrefix("Working"))
                default: break
                }
            }
            if case .claude(let usage?, _, _, _, _, _)? = parser.parse(swapped(claude), tool: .claude) { #expect(usage.tokens > 0) }
            for device in DeviceProfile.parse(swapped(bluetooth))?.devices ?? [] { #expect(device.battery.lowest.map((1...100).contains) ?? true) }
        }
        #expect(readable > 10, "Most answers are refused, so this tests little")
    }
}
