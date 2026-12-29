import Foundation
import Testing
@testable import JPYKit

/// The fast reading against a slow, plain one that parses every line of every file.
@Suite struct AgentSpeedTests {
    @Test(arguments: 1...6) func totalsEqualTheSlowReading(seed: UInt64) async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        var logs = SampleLogs(seed: seed)
        let store = fixture.root.appending(path: "tokens")
        var calendar = fixture.calendar
        calendar.timeZone = try #require(TimeZone(identifier: ["Asia/Kathmandu", "America/Los_Angeles", "Pacific/Kiritimati"][Int(seed) % 3]))
        let reader = AgentsReader(paths: fixture.paths(store: store))

        for tool in AgentTool.allCases {
            for number in 0..<8 { try logs.write(to: fixture.file(tool, "sample/\(number).jsonl"), tool: tool, now: fixture.now) }
        }
        for step in 0..<6 {
            // One reader goes on, one starts from the stored numbers, one has nothing.
            let readers = [reader, AgentsReader(paths: fixture.paths(store: store)), AgentsReader(paths: fixture.paths)]
            for tool in AgentTool.allCases {
                let expected = try SlowReading.days(in: fixture.paths[tool], tool: tool, now: fixture.now, calendar: calendar)
                #expect(expected.compactMap { $0 }.count > 3)
                for reader in readers {
                    let days = await reader.refresh(now: fixture.now, calendar: calendar, tools: [tool])[tool]?.days
                    #expect(days?.map(\.tokens) == expected, "step \(step)")
                    #expect(days?.allSatisfy { $0.isRead } == true)
                }
                let file = try fixture.file(tool, "sample/\(step).jsonl")
                switch step {
                case 0: try logs.finishLine(of: file, tool: tool)
                case 1: try logs.shrink(file)
                case 2: try logs.replace(file, tool: tool, now: fixture.now, sameSize: false)
                case 3: try logs.replace(file, tool: tool, now: fixture.now, sameSize: true)
                case 4: try logs.copy(file, to: fixture.file(tool, "sample/copy.jsonl"))
                default: break
                }
            }
        }
    }

    @Test func daysAppearOnlyWhenNoUnreadLogCanChangeThem() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        var logs = SampleLogs(seed: 9)
        for number in 0..<14 {
            // A log holds the days up to its last change.
            try logs.write(to: fixture.file(.claude, "sample/\(number).jsonl"), tool: .claude, now: fixture.now.addingTimeInterval(-Double(number) * 86_400), padding: 200_000)
        }
        let seen = Seen()
        let last = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar, tools: [.claude]) { await seen.add($0) }
        let final = try #require(last[.claude]?.days)
        let steps = await seen.days
        let start = try #require(steps.first)
        #expect(start.allSatisfy { !$0.isRead && $0.tokens == nil })
        #expect(final.allSatisfy { $0.isRead })
        for step in steps {
            for (day, end) in zip(step, final) where day.isRead { #expect(day == end) }
            #expect(step.drop { !$0.isRead }.allSatisfy { $0.isRead })
        }
        // Later passes only replace what is there.
        let count = steps.count
        try logs.finishLine(of: fixture.file(.claude, "sample/0.jsonl"), tool: .claude)
        _ = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar, tools: [.claude]) { await seen.add($0) }
        #expect(await seen.days.count == count)
    }

    @Test func partlyReadHistoryHidesWhatMayStillGrow() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = agentStamp("2026-01-07T12:00:00Z")
        let usage = [AgentUsage(date: agentStamp("2026-01-05T10:00:00Z"), tokens: 5), AgentUsage(date: agentStamp("2026-01-07T10:00:00Z"), tokens: 7)]
        let days = AgentDay.history(usage, now: now, calendar: calendar, unread: agentStamp("2026-01-05T23:00:00Z"))
        #expect(days.suffix(3).map(\.isRead) == [false, true, true])
        #expect(days.suffix(3).map(\.tokens) == [nil, nil, 7])
        let none = AgentDay.history(usage, now: now, calendar: calendar, unread: now)
        #expect(none.allSatisfy { !$0.isRead && $0.tokens == nil })
    }

    @Test func storedNumbersHoldNoTextAndSurviveOnlyIntact() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let store = fixture.root.appending(path: "tokens")
        var logs = SampleLogs(seed: 3)
        for tool in AgentTool.allCases { try logs.write(to: fixture.file(tool, "sample/a.jsonl"), tool: tool, now: fixture.now) }
        _ = await AgentsReader(paths: fixture.paths(store: store)).refresh(now: fixture.now, calendar: fixture.calendar)

        let data = try Data(contentsOf: store)
        for text in ["message", "request", "thread", "workbench", "sample", "Bash"] { #expect(data.range(of: Data(text.utf8)) == nil) }
        let mode = try FileManager.default.attributesOfItem(atPath: store.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let names = try FileManager.default.contentsOfDirectory(atPath: fixture.root.path)
        #expect(!names.contains { $0.hasPrefix(".") })

        let files = try AgentTokenStore.decode(data)
        #expect(files[.codex]?.count == 1 && files[.claude]?.count == 1)
        let again = try AgentTokenStore.decode(AgentTokenStore.encode(files, since: .distantPast))
        #expect(again == files)
        #expect(AgentTokenStore.encode(files, since: .distantFuture).count == 16)

        for broken in [Data(), data.prefix(8), data.dropLast(8), data.dropLast(3), Data(repeating: 0xFF, count: 4_096)] {
            #expect(throws: (any Error).self) { try AgentTokenStore.decode(Data(broken)) }
        }
        var flipped = data
        flipped[data.count / 2] ^= 1
        try flipped.write(to: store)
        #expect(AgentTokenStore.load(store).isEmpty)
        let days = await AgentsReader(paths: fixture.paths(store: store)).refresh(now: fixture.now, calendar: fixture.calendar)[.claude]?.days
        let expected = try SlowReading.days(in: fixture.paths.claude, tool: .claude, now: fixture.now, calendar: fixture.calendar)
        #expect(days?.map(\.tokens) == expected)
    }

    @Test func namesComeBackAfterARestart() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let paths = fixture.paths(store: fixture.root.appending(path: "tokens"))
        var logs = SampleLogs(seed: 4)
        for tool in AgentTool.allCases { try logs.write(to: fixture.file(tool, "sample/a.jsonl"), tool: tool, now: fixture.now) }
        let first = await AgentsReader(paths: paths).refresh(now: fixture.now, calendar: fixture.calendar)
        let second = await AgentsReader(paths: paths).refresh(now: fixture.now, calendar: fixture.calendar)
        for tool in AgentTool.allCases {
            #expect(second[tool]?.session?.project == "workbench")
            #expect(second[tool]?.session?.verb == first[tool]?.session?.verb)
            #expect(second[tool]?.runs == first[tool]?.runs)
        }
    }

    @Test func aLineLongerThanTheBufferIsReadWhole() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let file = try fixture.file(.claude, "sample/a.jsonl")
        let long = SampleLogs.claude(at: fixture.now, message: "long", request: nil, tokens: 7, padding: 5 << 20)
        let short = SampleLogs.claude(at: fixture.now, message: "short", request: nil, tokens: 2, padding: 0)
        try fixture.write([short, long, short, "", long], to: file)
        #expect(await fixture.usage(.claude) == 9)
    }

    @Test func fastDatesEqualTheSystemOnes() throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var random = Seeded(state: 5)
        for _ in 0..<2_000 {
            let text = String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ", Int.random(in: 2001...2100, using: &random), Int.random(in: 1...12, using: &random),
                              Int.random(in: 1...28, using: &random), Int.random(in: 0...23, using: &random), Int.random(in: 0...59, using: &random),
                              Int.random(in: 0...59, using: &random), Int.random(in: 0...999, using: &random))
            #expect(AgentTimestamp.date(text) == formatter.date(from: text), "\(text)")
        }
        for text in ["2024-02-29T00:00:00.000Z", "2026-12-31T23:59:59.999Z", "2100-02-28T12:00:00.001Z"] {
            #expect(AgentTimestamp.date(text) != nil && AgentTimestamp.date(text) == formatter.date(from: text))
        }
        for text in ["2026-02-29T00:00:00.000Z", "2026-01-07T12:00:00Z", "2026-01-07T12:00:00.000+", "2026-13-07T12:00:00.000Z", "", "2026-01-07 12:00:00.000Z"] {
            #expect(AgentTimestamp.date(text) == nil)
        }
    }
}

private actor Seen {
    var days: [[AgentDay]] = []
    func add(_ snapshots: [AgentTool: AgentSnapshot]) { if let known = snapshots[.claude]?.days { days.append(known) } }
}

private extension AgentFixture {
    func paths(store: URL) -> AgentPaths {
        var paths = paths
        paths.tokenStore = store
        return paths
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Invented logs with everything that makes counting hard. Each ends in a cut-off line.
private struct SampleLogs {
    private var random: Seeded
    private var rest: [URL: String] = [:]

    init(seed: UInt64) { random = Seeded(state: seed) }

    mutating func write(to file: URL, tool: AgentTool, now: Date, padding: Int = 3_000) throws {
        var lines = [tool == .claude ? "not JSON" : #"{"timestamp":"2026-01-01T00:00:00.000Z","type":"session_meta","payload":{"id":"thread-\#(random.next())","cwd":"/invented/workbench"}}"#]
        let age = Double.random(in: 0...(9 * 86_400), using: &random)
        var date = now.addingTimeInterval(-age - 4 * 86_400), total = [0, 0, 0]
        while date < now.addingTimeInterval(-60) {
            date += Double.random(in: 1...30_000, using: &random)
            let written = min(date, now.addingTimeInterval(-30))
            switch Int.random(in: 0..<10, using: &random) {
            case 0: lines.append(Self.filler(at: written, tool: tool, padding: padding))
            case 1 where lines.count > 1: lines.append(lines[Int.random(in: 1..<lines.count, using: &random)])
            case 2: total = [0, 0, 0]
            default: break
            }
            if tool == .claude {
                lines.append(Self.claude(at: written, message: "message-\(Int.random(in: 0..<40, using: &random))",
                                         request: Bool.random(using: &random) ? "request-\(Int.random(in: 0..<2, using: &random))" : nil,
                                         tokens: Int.random(in: 0...5_000, using: &random), padding: Int.random(in: 0...padding, using: &random)))
            } else {
                let last = [Int.random(in: 10...900, using: &random), Int.random(in: 0...9, using: &random), Int.random(in: 0...90, using: &random)]
                if Int.random(in: 0..<6, using: &random) > 0 { total = zip(total, last).map(+) }
                lines.append(Self.codex(at: written, total: total, last: last))
            }
        }
        let ending = lines.removeLast()
        try Data((lines.joined(separator: "\n") + "\n" + ending.prefix(ending.count / 2)).utf8).write(to: file)
        rest[file] = String(ending.dropFirst(ending.count / 2)) + "\n"
        try touch(file, now.addingTimeInterval(-Double.random(in: 0...20, using: &random)))
    }

    mutating func finishLine(of file: URL, tool: AgentTool) throws {
        let modified = try #require(AgentLogInfo(url: file)).modified
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((rest[file] ?? "").utf8))
        try handle.close()
        try touch(file, modified + 1)
    }

    func shrink(_ file: URL) throws {
        let info = try #require(AgentLogInfo(url: file))
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: info.size * 2 / 3)
        try handle.close()
        try touch(file, info.modified + 1)
    }

    /// Another file under the same name, or the same file written anew.
    mutating func replace(_ file: URL, tool: AgentTool, now: Date, sameSize: Bool) throws {
        let info = try #require(AgentLogInfo(url: file))
        try write(to: file, tool: tool, now: now)
        guard sameSize else {
            let new = file.appendingPathExtension("new")
            try FileManager.default.moveItem(at: file, to: new)
            _ = rename(new.path, file.path)
            return
        }
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: info.size)
        try handle.close()
        try touch(file, info.modified + 1)
    }

    func copy(_ file: URL, to other: URL) throws {
        try Data(contentsOf: file).write(to: other)
        try touch(other, #require(AgentLogInfo(url: file)).modified - 5)
    }

    private func touch(_ file: URL, _ date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func claude(at date: Date, message: String, request: String?, tokens: Int, padding: Int) -> String {
        let request = request.map { #""requestId":"\#($0)","# } ?? ""
        return #"{"cwd":"/invented/workbench",\#(request)"message":{"id":"\#(message)","content":[{"type":"text","text":"\#(String(repeating: "x", count: padding))"},{"type":"tool_use","name":"Bash"}],"usage":{"input_tokens":\#(tokens),"cache_creation_input_tokens":0,"cache_read_input_tokens":999,"output_tokens":0}},"type":"assistant","timestamp":"\#(stamp(date))"}"#
    }

    static func codex(at date: Date, total: [Int], last: [Int]) -> String {
        func usage(_ value: [Int]) -> String { #"{"input_tokens":\#(value[0]),"cached_input_tokens":\#(value[1]),"output_tokens":\#(value[2])}"# }
        return #"{"timestamp":"\#(stamp(date))","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":\#(usage(total)),"last_token_usage":\#(usage(last))}}}"#
    }

    /// Lines that talk about usage without being any.
    static func filler(at date: Date, tool: AgentTool, padding: Int) -> String {
        let quoted = #"say \"assistant\" and \"token_count\" "# + String(repeating: "y", count: padding)
        return tool == .claude
            ? #"{"type":"user","timestamp":"\#(stamp(date))","message":{"content":"\#(quoted)"}}"#
            : #"{"timestamp":"\#(stamp(date))","type":"response_item","payload":{"type":"message","content":"\#(quoted)"}}"#
    }
}

/// Written apart from the reader on purpose: whole files, every line, no shortcuts.
private enum SlowReading {
    static func days(in root: URL, tool: AgentTool, now: Date, calendar: Calendar) throws -> [UInt64?] {
        let files = try FileManager.default.subpathsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".jsonl") }
            .map { root.appending(path: $0) }
            .map { (url: $0, modified: AgentLogInfo(url: $0)?.modified ?? .distantPast) }
            .sorted { ($0.modified, $0.url.path) < ($1.modified, $1.url.path) }
        var claude: [String: (date: Date, tokens: Int)] = [:]
        var codex: [String: (date: Date, tokens: Int, rank: Int)] = [:]
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        for file in files {
            var own: [String: (date: Date, tokens: Int)] = [:]
            var previous: [Int]?
            for line in try Data(contentsOf: file.url).split(separator: 0x0A, omittingEmptySubsequences: false).dropLast() {
                guard let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let date = (entry["timestamp"] as? String).flatMap(formatter.date) else { continue }
                if tool == .claude {
                    guard entry["type"] as? String == "assistant", let message = entry["message"] as? [String: Any],
                          let id = message["id"] as? String, let usage = message["usage"] as? [String: Int] else { continue }
                    let tokens = usage["input_tokens", default: 0] + usage["cache_creation_input_tokens", default: 0] + usage["output_tokens", default: 0]
                    own["\(id) \(entry["requestId"] as? String ?? "-")"] = (date, tokens)
                } else {
                    guard let payload = entry["payload"] as? [String: Any], payload["type"] as? String == "token_count",
                          let info = payload["info"] as? [String: [String: Int]] else { continue }
                    func counts(_ name: String) -> [Int] { ["input_tokens", "cached_input_tokens", "output_tokens"].map { info[name]?[$0] ?? 0 } }
                    let total = counts("total_token_usage"), before = previous
                    previous = total
                    var change = counts("last_token_usage"), rank = before == nil ? 0 : 2
                    if total == before { (change, rank) = ([0, 0, 0], 1) }
                    else if let before, zip(total, before).allSatisfy(>=) { change = zip(total, before).map(-) }
                    let sample = (date: date, tokens: change[0] - min(change[0], change[1]) + change[2], rank: rank)
                    let key = "\(date.timeIntervalSinceReferenceDate) \(total)"
                    if let known = codex[key], (known.rank, known.tokens) >= (sample.rank, sample.tokens) { continue }
                    codex[key] = sample
                }
            }
            claude.merge(own) { $0.date > $1.date ? $0 : $1 }
        }

        let usage = claude.values.map { ($0.date, $0.tokens) } + codex.values.filter { $0.rank != 1 }.map { ($0.date, $0.tokens) }
        let today = calendar.startOfDay(for: now)
        return (0..<14).reversed().map { back in
            let day = calendar.date(byAdding: .day, value: -back, to: today)!
            let counts = usage.filter { $0.0 <= now && calendar.isDate($0.0, inSameDayAs: day) }.map(\.1)
            return counts.isEmpty ? nil : UInt64(counts.reduce(0, +))
        }
    }
}
