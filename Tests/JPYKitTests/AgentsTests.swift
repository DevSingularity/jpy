import Foundation
import Testing
@testable import JPYKit

@Suite struct AgentsTests {
    @Test func knowsWhetherAnybodyCodesHere() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "jpy-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = AgentPaths.local(home: home, environment: [:])
        #expect(!paths.isUsed)
        try FileManager.default.createDirectory(at: paths.claude, withIntermediateDirectories: true)
        #expect(paths.isUsed)
    }

    @Test func claudeUsesLastReportForMessageAndRequestAcrossNestedLogs() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let project = try fixture.file(.claude, "sample/session.jsonl")
        let child = try fixture.file(.claude, "sample/session/subagents/child.jsonl")
        try fixture.write([
            claude("2026-01-07T01:00:00Z", input: 10, output: 1),
            claude("2026-01-07T01:00:01Z", input: 10, output: 3),
            claude("2026-01-07T02:00:00Z", request: "request-2", input: 8, output: 2),
        ], to: project)
        try fixture.write([claude("2026-01-07T01:00:02Z", input: 10, output: 7)], to: child, modifiedBy: 1)

        let snapshots = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar)
        let snapshot = try #require(snapshots[.claude])
        #expect(snapshot.days.last?.tokens == 37)
        #expect(snapshot.session?.project == "sample")
        #expect(snapshot.session?.verb == .editing)
    }

    @Test func codexCountsCumulativeDeltasAndCollapsesReplay() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let original = try fixture.file(.codex, "2026/01/07/original.jsonl")
        let fork = try fixture.file(.codex, "2026/01/07/fork.jsonl")
        let replayOnly = try fixture.file(.codex, "2026/01/07/short-fork.jsonl")
        let first = codex("2026-01-07T01:00:00Z", total: [100, 40, 20], last: [20, 5, 3])
        let second = codex("2026-01-07T01:00:01Z", total: [170, 80, 29], last: [40, 25, 7])
        let repeated = codex("2026-01-07T01:00:02Z", total: [170, 80, 29], last: [40, 25, 7])
        try fixture.write([
            #"{"type":"session_meta","payload":{"cwd":"/synthetic/workbench"}}"#,
            first, second, repeated,
            #"{"type":"response_item","payload":{"type":"function_call","name":"grep_files"}}"#,
        ], to: original, modifiedBy: 2)
        try fixture.write([
            second,
            codex("2026-01-07T01:00:03Z", total: [180, 83, 31], last: [10, 3, 2]),
            codex("2026-01-07T01:00:04Z", total: [12, 3, 2], last: [12, 3, 2]),
        ], to: fork)

        try fixture.write([repeated], to: replayOnly)

        let snapshots = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar)
        let snapshot = try #require(snapshots[.codex])
        #expect(snapshot.days.last?.tokens == 18 + 39 + 9 + 11)
        #expect(snapshot.session?.project == "workbench")
        #expect(snapshot.session?.verb == .reading)
    }

    @Test func incrementalReadsWaitForCompleteLinesAndNoticeReplacement() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let file = try fixture.file(.claude, "sample/session.jsonl")
        let first = claude("2026-01-07T01:00:00Z", input: 5, output: 5)
        let second = claude("2026-01-07T02:00:00Z", request: "request-2", input: 20, output: 10)
        let padding = String(repeating: " ", count: 600_000)
        try fixture.write(first + "\n" + padding + second.dropLast(), to: file)
        #expect(await fixture.usage(.claude) == 15)

        try fixture.append("}\n", to: file, modifiedBy: 1)
        #expect(await fixture.usage(.claude) == 50)
        #expect(await fixture.usage(.claude) == 50)

        try fixture.write([claude("2026-01-07T03:00:00Z", input: 20, output: 20)], to: file, modifiedBy: 2)
        #expect(await fixture.usage(.claude) == 45)

        try fixture.write([first, second], to: file, modifiedBy: 3, atomic: true)
        #expect(await fixture.usage(.claude) == 50)

        let rotated = try fixture.file(.claude, "sample/rotated.jsonl")
        try FileManager.default.moveItem(at: file, to: rotated)
        try fixture.write([claude("2026-01-07T04:00:00Z", request: "request-3", input: 7, output: 3)], to: file, modifiedBy: 4)
        #expect(await fixture.usage(.claude) == 65)
    }

    @Test func localDaysCrossMidnightAndDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let now = agentStamp("2026-03-09T08:00:00Z")
        let days = AgentDay.history([
            AgentUsage(date: agentStamp("2026-03-08T07:59:59Z"), tokens: 7),
            AgentUsage(date: agentStamp("2026-03-08T08:00:00Z"), tokens: 11),
            AgentUsage(date: agentStamp("2026-03-09T07:00:00Z"), tokens: 5),
            AgentUsage(date: agentStamp("2026-03-09T09:00:00Z"), tokens: 100),
            AgentUsage(date: agentStamp("2026-02-20T12:00:00Z"), tokens: 100),
        ], now: now, calendar: calendar)
        #expect(days.count == 14)
        #expect(Array(days.suffix(3)).map(\.tokens) == [7, 11, 5])
        #expect(days[13].date.timeIntervalSince(days[12].date) == 23 * 3_600)
    }

    @Test func newestCodexLimitsCanArriveWithoutUsage() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let early = try fixture.file(.codex, "2026/01/07/early.jsonl")
        let late = try fixture.file(.codex, "2026/01/07/late.jsonl")
        try fixture.write([
            #"{"timestamp":"2026-01-07T01:00:00Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"primary":{"used_percent":10,"window_minutes":300,"resets_at":1767780000}}}}"#,
        ], to: early, modifiedBy: 2)
        try fixture.write([
            #"{"timestamp":"2026-01-07T02:00:00Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"primary":{"used_percent":25,"window_minutes":300,"resets_at":1767780000}}}}"#,
            #"{"timestamp":"2026-01-07T02:00:01Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"premium","primary":null,"secondary":null}}}"#,
        ], to: late)
        let closed = await fixture.reader.compactData(now: fixture.now, sources: [.codex], includesLimits: true)
        #expect(closed.limits[.codex]?.fiveHour?.remaining == 0.75)
        let snapshot = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar)[.codex]
        #expect(snapshot?.limits.fiveHour?.remaining == 0.75)
        #expect(snapshot?.days.allSatisfy { $0.tokens == nil } == true)
    }

    @Test func claudeLimitsExpireSeparately() throws {
        let parser = AgentLogParser()
        let limits = try parser.claudeLimits(Data(#"{"five_hour":{"used_percentage":40,"resets_at":101},"seven_day":{"used_percentage":85,"resets_at":200}}"#.utf8))
        let fiveHour = try #require(limits.fiveHour)
        let weekly = try #require(limits.weekly)
        #expect(fiveHour.remaining == 0.6)
        #expect(!fiveHour.isExpired(at: Date(timeIntervalSince1970: 100)))
        #expect(fiveHour.isExpired(at: Date(timeIntervalSince1970: 101)))
        #expect(!weekly.isExpired(at: Date(timeIntervalSince1970: 101)))
        #expect(weekly.isExpired(at: Date(timeIntervalSince1970: 200)))
        let missing = try parser.claudeLimits(Data(#"{"five_hour":null}"#.utf8))
        #expect(missing.fiveHour == nil)
        #expect(missing.weekly == nil)
    }

    @Test func hiddenScanUsesOnlyRecentModificationTimes() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let stale = try fixture.file(.claude, "sample/stale.jsonl")
        let active = try fixture.file(.codex, "2026/01/07/active.jsonl")
        try fixture.write("invalid JSON", to: stale, modifiedBy: -46)
        try fixture.write("invalid JSON", to: active, modifiedBy: -8)
        let writes = await fixture.reader.compactData(now: fixture.now, sources: [.codex, .claude], includesLimits: false).writes
        #expect(writes[.claude] == nil)
        #expect(writes[.codex] == fixture.now.addingTimeInterval(-8))
    }

    @Test func logRootsRespectEnvironmentOverrides() {
        let home = URL(fileURLWithPath: "/synthetic/home", isDirectory: true)
        let paths = AgentPaths.local(home: home, environment: [
            "CODEX_HOME": "/synthetic/codex-config",
            "CLAUDE_CONFIG_DIR": "/synthetic/claude-config",
        ])
        #expect(paths.codex.path == "/synthetic/codex-config/sessions")
        #expect(paths.claude.path == "/synthetic/claude-config/projects")
        #expect(paths.claudeLimits.path == "/synthetic/home/Library/Application Support/jpy/claude-limits.json")
    }

    @Test func movedFoldersAreChosenAndNamed() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        for folder in [".claude/projects", ".claude-work/projects"] { try FileManager.default.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true) }

        var options = AgentsOptions()
        #expect(options.sources == [.codex, .claude])
        options.addFolder(home.appending(path: "tools/codex/sessions"), for: .codex, home: home)
        let moved = AgentSource(tool: .codex, folder: home.appending(path: "tools/codex").standardizedFileURL.path)
        #expect(options.sources == [moved, .claude], "Nothing is in the usual place, so the chosen folder takes over.")

        options.addFolder(home.appending(path: ".claude-work"), for: .claude, home: home)
        options.addFolder(home.appending(path: ".claude-work/projects"), for: .claude, home: home)
        options.addFolder(home.appending(path: ".claude"), for: .claude, home: home)
        let work = AgentSource(tool: .claude, folder: home.appending(path: ".claude-work").standardizedFileURL.path)
        #expect(options.sources == [moved, .claude, work])
        #expect(options.sources.map(options.title) == ["Codex", "Claude", "Work"])
        options.accounts[1].name = "Private\n and much too long for a tab"
        #expect(options.title(of: .claude).count <= AgentAccount.nameLimit && options.title(of: .claude).hasPrefix("Privat"))

        var values = PreferenceValues()
        values.agentsOptions = options
        #expect(try Preferences.decode(#require(Preferences.encode(values))).agentsOptions == options)
        options.accounts = []
        #expect(options.sources == [.codex, .claude])
    }

    @Test func eachAccountHasItsOwnNumbers() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let folder = fixture.root.appending(path: "work"), work = AgentSource(tool: .claude, folder: folder.path)
        let log = folder.appending(path: "projects/sample/one.jsonl")
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fixture.write([claude("2026-01-07T10:00:00Z", input: 100, output: 20)], to: log)
        try fixture.write([claude("2026-01-07T11:00:00Z", request: "request-2", input: 1, output: 1)], to: fixture.file(.claude, "sample/two.jsonl"))
        for (used, file) in [(40, fixture.paths.claudeLimits), (90, folder.appending(path: ClaudeLimitSetup.limitsName))] {
            try fixture.write(#"{"five_hour":{"used_percentage":\#(used),"resets_at":\#(Int(fixture.now.timeIntervalSince1970) + 3_600)}}"#, to: file)
        }
        let snapshots = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar, sources: [.claude, work])
        #expect(snapshots[work]?.days.last?.tokens == 125 && snapshots[.claude]?.days.last?.tokens == 7)
        #expect(snapshots[work]?.limits.fiveHour?.remaining == AgentLimit(usedPercent: 90, resetEpoch: 1)?.remaining)
        #expect(snapshots[.claude]?.limits.fiveHour?.remaining == AgentLimit(usedPercent: 40, resetEpoch: 1)?.remaining)
        let closed = await fixture.reader.compactData(now: fixture.now, sources: [.claude, work], includesLimits: true, includesRuns: true)
        #expect(closed.limits[work] == snapshots[work]?.limits && Set(closed.writes.keys) == [.claude, work])

        var options = AgentsOptions(accounts: [AgentAccount(tool: .claude, name: "Private"), AgentAccount(tool: .claude, folder: folder.path, name: "Work")])
        (options.tools, options.compact) = ([.claude], .both)
        #expect(closed.item(options: options, now: fixture.now)?.leading == "Private")
        let run = AgentRun(id: "a", source: work, turn: AgentTurn(.began, at: .now), lastWrite: .now, folder: "/w", session: "abcdefgh")
        #expect(run.resumeCommand == "cd '/w' && CLAUDE_CONFIG_DIR='\(folder.path)' claude --resume abcdefgh")
    }

    @Test func missingAndPartialSavedOptionsKeepDefaults() throws {
        let old = Preferences.decode(Data(#"{"agentsOptions":{},"hoverDelay":0.7}"#.utf8))
        #expect(old.agentsOptions == AgentsOptions())
        #expect(old.hoverDelay == 0.7)

        let raw = Data(#"{"agentsOptions":{"tools":["claude","claude","codex"],"hero":"tokens","showsProject":false}}"#.utf8)
        let values = Preferences.decode(raw)
        #expect(values.agentsOptions.orderedTools == [.claude, .codex])
        #expect(values.agentsOptions.hero == .tokens)
        #expect(values.agentsOptions.compact == .limit)
        #expect(values.agentsOptions.showsPace)
        #expect(!values.agentsOptions.showsProject)
        let encoded = try #require(Preferences.encode(values))
        #expect(Preferences.decode(encoded).agentsOptions == values.agentsOptions)
    }

    @Test func toolVisibilityRetainsAnOrderAndOneTool() {
        var options = AgentsOptions()
        options.moveFirst(.claude)
        #expect(options.orderedTools == [.claude, .codex])
        options.setShown(.claude, false)
        options.setShown(.codex, false)
        #expect(options.orderedTools == [.codex])
        options.setShown(.claude, true)
        #expect(options.orderedTools == [.codex, .claude])
    }

    @Test func compactModesKeepToolAndLimitMatched() throws {
        let now = agentStamp("2026-01-07T12:00:00Z")
        let codex = try #require(AgentLimit(usedPercent: 90, resetEpoch: now.timeIntervalSince1970 + 20))
        let claude = try #require(AgentLimit(usedPercent: 80, resetEpoch: now.timeIntervalSince1970 + 100))
        var data = AgentCompactData(writes: [.codex: now.addingTimeInterval(-6)],
                                    limits: [.codex: AgentLimits(fiveHour: codex), .claude: AgentLimits(fiveHour: claude)])
        var options = AgentsOptions(tools: [.claude, .codex], compact: .working)
        #expect(data.item(options: options, now: now)?.text == "Codex")
        options.compact = .limit
        #expect(data.item(options: options, now: now)?.text == 0.20.formatted(.percent))
        options.compact = .both
        let current = try #require(data.item(options: options, now: now))
        #expect(current.leading == "Codex")
        #expect(current.text == 0.10.formatted(.percent))
        #expect(current.tint == Theme.orange)
        #expect(data.nextExpiry(options: options, now: now) == codex.resetsAt)
        options.lowLimitPercent = 0
        #expect(data.item(options: options, now: now)?.tint == Theme.violet)
        #expect(data.item(options: options, now: codex.resetsAt)?.text == "Codex")
        #expect(data.item(options: options, now: now.addingTimeInterval(46))?.leading == "Claude")
        options.setShown(.codex, false)
        #expect(data.item(options: options, now: now)?.leading == "Claude")
        data.limits = [:]
        #expect(data.item(options: options, now: now) == nil)
        options = AgentsOptions(compact: .limit)
        #expect(data.item(options: options, now: now)?.text == "Codex")
    }

    @Test func aUsedUpLimitShowsWhenItIsBack() throws {
        let now = agentStamp("2026-01-07T12:00:00Z")
        let used = try #require(AgentLimit(usedPercent: 100, resetEpoch: now.timeIntervalSince1970 + 3_600))
        let item = AgentCompactData(limits: [.codex: AgentLimits(fiveHour: used)]).item(options: AgentsOptions(), now: now)
        #expect(item?.text == used.resetsAt.formatted(date: .omitted, time: .shortened) && item?.spoken?.hasPrefix("Codex limit reached") == true)
    }

    @Test func largeHistoryCountsFitTheTokenHero() {
        #expect(UInt64(12).shortAgentCount == UInt64(12).formatted())
        #expect(UInt64.max.shortAgentCount.count <= 8)
    }

    @Test func forecastsUseOnlyTheCurrentWindow() throws {
        let reset = agentStamp("2026-01-07T12:00:00Z")
        let fast = try #require(AgentLimit(usedPercent: 80, resetEpoch: reset.timeIntervalSince1970))
        let mid = reset.addingTimeInterval(-9_000)
        #expect(fast.evenPace(at: mid, for: .fiveHour) == 0.5)
        #expect(fast.projectedRunout(at: mid, in: .fiveHour) == reset.addingTimeInterval(-6_750))
        #expect(fast.projectedRunout(at: reset, in: .fiveHour) == nil)
        #expect(fast.projectedRunout(at: reset.addingTimeInterval(-18_000), in: .fiveHour) == nil)
        let unused = try #require(AgentLimit(usedPercent: 49, resetEpoch: reset.timeIntervalSince1970))
        #expect(unused.projectedRunout(at: mid, in: .fiveHour) == nil)
        #expect(unused.resetsSoonWithMostUnused(at: reset.addingTimeInterval(-86_400)))
        #expect(!unused.resetsSoonWithMostUnused(at: reset.addingTimeInterval(-86_401)))
        #expect(!unused.resetsSoonWithMostUnused(at: reset))
        #expect(!fast.resetsSoonWithMostUnused(at: mid))
    }

    @Test @MainActor func demoHonorsVisibility() {
        let preferences = Preferences(defaults: nil)
        let model = AgentsModel(preferences: preferences)
        model.loadDemo()
        preferences.values.setShowsWhileClosed(.agents, false)
        #expect(model.compact == nil)
        #expect(model.samplingMode == nil)
    }

    @Test @MainActor func closedSamplingStopsWhenThePreferenceTurnsOff() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let preferences = Preferences(defaults: nil)
        preferences.values.setShowsWhileClosed(.agents, false)
        let model = AgentsModel(preferences: preferences, reader: fixture.reader)
        defer { model.stop() }
        model.options.compact = .working
        model.start()
        #expect(model.samplingMode == nil)
        preferences.values.setShowsWhileClosed(.agents, true)
        try await eventually("Starts a metadata scan when enabled") {
            model.samplingMode == .closed([.codex, .claude], includesLimits: false, includesRuns: false)
        }
        model.options.compact = .both
        model.options.setShown(.codex, false)
        try await eventually("Changes the hidden scan to one tool and its limits") {
            model.samplingMode == .closed([.claude], includesLimits: true, includesRuns: false)
        }
        model.setVisible(true)
        #expect(model.samplingMode == .visible([.claude]))
        preferences.values.setShowsWhileClosed(.agents, false)
        #expect(model.samplingMode == .visible([.claude]))
        model.setVisible(false)
        #expect(model.samplingMode == nil)
        preferences.values.setShowsWhileClosed(.agents, true)
        try await eventually("Resumes while closed") { model.samplingMode != nil }
        preferences.values.setShowsWhileClosed(.agents, false)
        try await eventually("Cancels closed sampling without appearing") { model.samplingMode == nil }
    }

    @Test func coldCompactLimitReadsOnlyRequestedToolsAndCompleteTailRows() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let file = try fixture.file(.codex, "2026/01/07/session.jsonl")
        let row = #"{"timestamp":"2026-01-07T11:00:00Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"primary":{"used_percent":25,"window_minutes":300,"resets_at":1767805200}}}}"#
        try fixture.write(String(repeating: " ", count: 200_000) + "\n" + row + "\n" + #"{"type":"#, to: file)
        let disabled = await fixture.reader.compactData(now: fixture.now, sources: [.claude], includesLimits: true)
        #expect(disabled.limits[.codex] == nil)
        let metadata = await fixture.reader.compactData(now: fixture.now, sources: [.codex], includesLimits: false)
        #expect(metadata.limits.isEmpty)
        let cold = await fixture.reader.compactData(now: fixture.now, sources: [.codex], includesLimits: true)
        #expect(cold.limits[.codex]?.fiveHour?.remaining == 0.75)
        #expect(cold.limits[.claude] == nil)
    }

    private func claude(_ date: String, request: String = "request-1", input: Int, output: Int) -> String {
        #"{"type":"assistant","timestamp":"\#(date)","cwd":"/synthetic/sample","requestId":"\#(request)","message":{"id":"message-1","model":"example","usage":{"input_tokens":\#(input),"cache_creation_input_tokens":5,"cache_read_input_tokens":100,"output_tokens":\#(output)},"content":[{"type":"tool_use","name":"Edit"}]}}"#
    }

    private func codex(_ date: String, total: [Int], last: [Int]) -> String {
        func usage(_ values: [Int]) -> String {
            #"{"input_tokens":\#(values[0]),"cached_input_tokens":\#(values[1]),"output_tokens":\#(values[2])}"#
        }
        return #"{"timestamp":"\#(date)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":\#(usage(total)),"last_token_usage":\#(usage(last))}}}"#
    }
}

struct AgentFixture {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let paths: AgentPaths
    let reader: AgentsReader
    let now = agentStamp("2026-01-07T12:00:00Z")
    let calendar: Calendar

    init() throws {
        paths = AgentPaths(codex: root.appending(path: "sessions"), claude: root.appending(path: "projects"),
                           claudeLimits: root.appending(path: "claude-limits.json"))
        reader = AgentsReader(paths: paths)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        self.calendar = calendar
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func file(_ tool: AgentTool, _ location: String) throws -> URL {
        let file = paths[tool].appending(path: location)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return file
    }

    func write(_ lines: [String], to file: URL, modifiedBy: Double = 0, atomic: Bool = false) throws {
        try write(lines.joined(separator: "\n") + "\n", to: file, modifiedBy: modifiedBy, atomic: atomic)
    }

    func write(_ text: String, to file: URL, modifiedBy: Double = 0, atomic: Bool = false) throws {
        try Data(text.utf8).write(to: file, options: atomic ? .atomic : [])
        try modified(file, by: modifiedBy)
    }

    func append(_ text: String, to file: URL, modifiedBy: Double) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try modified(file, by: modifiedBy)
    }

    private func modified(_ file: URL, by delay: Double) throws {
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(delay)], ofItemAtPath: file.path)
    }

    func usage(_ tool: AgentTool) async -> UInt64? {
        await reader.refresh(now: now, calendar: calendar)[AgentSource(tool: tool)]?.days.last?.tokens
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

func agentStamp(_ value: String) -> Date {
    ISO8601DateFormatter().date(from: value) ?? .distantPast
}
