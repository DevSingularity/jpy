import Foundation
import Testing
@testable import JPYKit

struct AgentRunTests {
    private let now = agentStamp("2026-01-07T12:00:00Z")

    private func claude(_ time: String, _ stop: String?, text: String = "x") -> String {
        let reason = stop.map { "\"\($0)\"" } ?? "null"
        return #"{"type":"assistant","timestamp":"2026-01-07T\#(time)Z","cwd":"/w/site","message":{"stop_reason":\#(reason),"content":[{"type":"text","text":"\#(text)"}]}}"#
    }

    private func user(_ time: String, _ text: String, more: String = "") -> String {
        #"{"type":"user","timestamp":"2026-01-07T\#(time)Z","message":{"content":"\#(text)"}\#(more)}"#
    }

    private func result(_ time: String) -> String {
        #"{"type":"user","timestamp":"2026-01-07T\#(time)Z","message":{"content":[{"type":"tool_result","tool_use_id":"t","content":"say \"assistant\"","role":"assistant"}]}}"#
    }

    private func codex(_ time: String, _ type: String, more: String = "") -> String {
        #"{"timestamp":"2026-01-07T\#(time)Z","type":"event_msg","payload":{"type":"\#(type)"\#(more)}}"#
    }

    private func meta(_ id: String, parent: String? = nil) -> String {
        #"{"timestamp":"2026-01-07T10:00:00Z","type":"session_meta","payload":{"id":"\#(id)","cwd":"/w/project"\#(parent.map { ",\"parent_thread_id\":\"\($0)\"" } ?? "")}}"#
    }

    /// The open tile and the closed notch read in different ways and must agree.
    private func runs(_ fixture: AgentFixture, _ tool: AgentTool, at now: Date? = nil) async -> [AgentRun] {
        let now = now ?? fixture.now
        let closed = await AgentsReader(paths: fixture.paths).compactData(now: now, tools: [tool], includesLimits: false, includesRuns: true).runs
        let open = await fixture.reader.refresh(now: now, calendar: fixture.calendar, tools: [tool])[tool]?.runs ?? []
        #expect(AgentRun.ordered(closed, at: now) == AgentRun.ordered(open, at: now))
        return AgentRun.ordered(open, at: now)
    }

    @Test func claudeTurnsWorkEndAndGoOn() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let file = try fixture.file(.claude, "p/s.jsonl")
        try fixture.write([user("11:48:00", "go"), claude("11:49:00", "tool_use"), result("11:59:55")], to: file, modifiedBy: -5)
        var run = try #require(await runs(fixture, .claude).first)
        #expect(run.status(at: now) == "Working 12m" && run.project == "site")
        #expect(run.status(at: now + 175) == "Quiet 3m")
        try fixture.append(claude("11:59:58", "end_turn") + "\n", to: file, modifiedBy: -1)
        run = try #require(await runs(fixture, .claude).first)
        #expect(run.turn.hasAnswer && run.status(at: now) == "Quiet")
        try fixture.append(claude("11:59:59", "tool_use") + "\n", to: file, modifiedBy: 0)
        run = try #require(await runs(fixture, .claude).first)
        #expect(!run.turn.hasAnswer && run.status(at: now) == "Working")
    }

    @Test func claudeNotesAreNotPrompts() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let file = try fixture.file(.claude, "p/s.jsonl")
        let notes = [user("11:58:00", "<command-name>/x</command-name>"), user("11:58:01", "note", more: #","isMeta":true"#),
                     user("11:58:02", "summary", more: #","isCompactSummary":true"#), result("11:58:03")]
        try fixture.write(notes, to: file)
        #expect(await runs(fixture, .claude).isEmpty)
        try fixture.write([user("11:00:00", "go"), claude("11:30:00", "end_turn")] + notes, to: file, modifiedBy: 1)
        #expect(await runs(fixture, .claude).first?.status(at: now) == "Quiet 30m")
        try fixture.write([user("11:50:00", "go"), claude("11:51:00", "tool_use"), user("11:55:00", "[Request interrupted by user]")], to: file, modifiedBy: 2)
        let run = try #require(await runs(fixture, .claude).first)
        #expect(!run.turn.hasAnswer && run.status(at: now) == "Quiet 5m")
    }

    @Test func codexMarksTurnsItself() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let done = try fixture.file(.codex, "a.jsonl"), failed = try fixture.file(.codex, "b.jsonl"), open = try fixture.file(.codex, "c.jsonl")
        try fixture.write([meta("a"), codex("11:50:00", "task_started"), codex("11:55:00", "task_complete", more: #","duration_ms":300000"#)], to: done)
        try fixture.write([meta("b"), codex("11:50:00", "task_started"), codex("11:56:00", "task_complete", more: #","error":{"m":1}"#)], to: failed)
        try fixture.write([meta("c"), codex("11:52:00", "task_started")], to: open)
        let runs = await runs(fixture, .codex)
        #expect(runs.map(\.id) == ["c", "b", "a"])
        #expect(runs.map { $0.status(at: now) } == ["Working 8m", "Quiet 4m", "Quiet 5m"])
        #expect(runs.map(\.turn.hasAnswer) == [false, false, true])
    }

    @Test func helpersCountForTheSessionThatStartedThem() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        try fixture.write([user("11:40:00", "go"), claude("11:45:00", "end_turn")], to: fixture.file(.claude, "p/s.jsonl"), modifiedBy: -900)
        try fixture.write([claude("11:59:00", "tool_use")], to: fixture.file(.claude, "p/s/subagents/h.jsonl"), modifiedBy: -10)
        try fixture.write([meta("top"), codex("11:40:00", "task_started")], to: fixture.file(.codex, "a.jsonl"), modifiedBy: -600)
        try fixture.write([meta("child", parent: "top"), codex("11:41:00", "task_started")], to: fixture.file(.codex, "b.jsonl"), modifiedBy: -10)
        for tool in AgentTool.allCases {
            let runs = await runs(fixture, tool)
            #expect(runs.count == 1 && runs[0].status(at: now) == "Working 20m")
        }
    }

    @Test func longLogsAreReadFromTheEndWithoutClaimingTooMuch() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let filler = (0..<400).map { _ in result("11:30:00").replacingOccurrences(of: "say", with: String(repeating: "y", count: 1_000)) }
        try fixture.write([meta("long"), codex("10:00:00", "task_started")] + filler + [codex("11:59:00", "task_complete", more: #","duration_ms":7140000"#)], to: fixture.file(.codex, "a.jsonl"))
        try fixture.write([user("10:00:00", "go")] + filler + [claude("11:55:00", "tool_use")], to: fixture.file(.claude, "p/s.jsonl"))
        let codex = try #require(await fixture.reader.compactData(now: now, tools: [.codex], includesLimits: false, includesRuns: true).runs.first)
        #expect(codex.id == "long" && codex.project == "project" && codex.turn.end!.timeIntervalSince(codex.turn.start) == 7_140)
        let claude = try #require(await fixture.reader.compactData(now: now, tools: [.claude], includesLimits: false, includesRuns: true).runs.first)
        #expect(claude.status(at: now) == "Working 5m")
        #expect(await fixture.reader.compactData(now: now, tools: AgentTool.allCases, includesLimits: false).runs.isEmpty)
        #expect(await fixture.reader.refresh(now: now, calendar: fixture.calendar)[.claude]?.runs.first?.status(at: now) == "Working 2h 0m")
    }

    @Test func oldSessionsLeaveTheList() {
        let run = AgentRun(id: "a", tool: .claude, turn: AgentTurn(.began, at: now), lastWrite: now)
        #expect(AgentRun.ordered([run], at: now + 3_599).count == 1 && AgentRun.ordered([run], at: now + 3_600).isEmpty)
    }

    @Test func doneIsSaidOnceAndOnlyWhenItIsWorthIt() {
        func run(_ id: String, start: Double, end: Double, mark: AgentTurnMark = .answered(nil), helper: Double? = nil) -> AgentRun {
            var turn = AgentTurn(.began, at: now + start)
            turn.absorb(mark, at: now + end)
            return AgentRun(id: id, tool: .codex, turn: turn, lastWrite: now + end, helperWrite: helper.map { now + $0 })
        }
        var notices = AgentDoneNotices()
        #expect(notices.next([run("before", start: -300, end: -60)], now: now) == nil)
        let runs = [run("before", start: -300, end: -60), run("short", start: 0, end: 60), run("stopped", start: 0, end: 90, mark: .stopped),
                    run("helped", start: 0, end: 90, helper: 95), run("long", start: 0, end: 90)]
        #expect(notices.next(runs, now: now + 99) == nil)
        #expect(notices.next(runs, now: now + 100)?.id == "long")
        #expect(notices.next(runs, now: now + 130) == nil)
        #expect(notices.next(runs, now: now + 160)?.id == "helped")
        #expect(notices.next([run("long", start: 200, end: 300)], now: now + 320)?.id == "long")
    }

    @Test func closedNotchCountsWorkingSessions() {
        func run(_ id: String, tool: AgentTool = .claude, quiet: Double = 0) -> AgentRun {
            AgentRun(id: id, tool: tool, turn: AgentTurn(.began, at: now), lastWrite: now - quiet)
        }
        var options = AgentsOptions()
        #expect(options.compact == .limit && options.hero == .limits && !options.saysWhenDone)
        options.compact = .sessions
        let data = AgentCompactData(runs: [run("a"), run("b", quiet: 20), run("c", quiet: 60), run("d", tool: .codex)])
        #expect(data.item(options: options, now: now)?.text == "3 working")
        #expect(data.nextExpiry(options: options, now: now) == now + 40)
        options.setShown(.codex, false)
        #expect(data.item(options: options, now: now)?.text == "2 working")
        #expect(data.item(options: options, now: now + 60) == nil)
    }

    @Test @MainActor func closedNotchReadsSessionsOnlyWhenAsked() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let model = AgentsModel(preferences: Preferences(defaults: nil), reader: fixture.reader)
        defer { model.stop() }
        model.start()
        #expect(model.samplingMode == .closed([.codex, .claude], includesLimits: true, includesRuns: false))
        model.options.saysWhenDone = true
        try await eventually("the notice needs sessions") { model.samplingMode == .closed([.codex, .claude], includesLimits: true, includesRuns: true) }
        model.options.saysWhenDone = false
        model.options.compact = .sessions
        try await eventually("the count needs sessions") { model.samplingMode == .closed([.codex, .claude], includesLimits: false, includesRuns: true) }
        model.preferences.values.setShowsWhileClosed(.agents, false)
        try await eventually("nothing shows it") { model.samplingMode == nil }
    }

    @Test func namesFromLogsAreCleanedAndShort() {
        #expect(UntrustedText.name("a\u{202E}b\n\u{200B}") == #"a\u{202E}b\u{A}\u{200B}"#)
        #expect(UntrustedText.name("a-very-long-project-name", limit: 12) == "a-very…-name")
        #expect(AgentAlert.done(.claude, project: "a-very-long-project-name").event.text == "a-very-…t-name done")
        #expect(AgentAlert.done(.claude, project: nil).event.text == "Claude done")
    }

    @Test @MainActor func olderSavedOptionsStillLoad() throws {
        let defaults = try #require(UserDefaults(suiteName: "jpy-agents-\(UUID().uuidString)"))
        defaults.set(Data(#"{"agentsOptions":{"tools":["claude"],"compact":"both","hero":"tokens","lowLimitPercent":5}}"#.utf8), forKey: Preferences.key)
        let options = Preferences(defaults: defaults).values.agentsOptions
        #expect(options.tools == [.claude] && options.compact == .both && options.hero == .tokens && !options.saysWhenDone)
    }
}
