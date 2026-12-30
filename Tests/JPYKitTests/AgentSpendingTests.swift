import Foundation
import Testing
@testable import JPYKit

struct AgentSpendingTests {
    private func claude(_ time: String, _ id: String, folder: String, tokens: Int) -> String {
        #"{"type":"assistant","timestamp":"2026-01-07T\#(time)Z","cwd":"\#(folder)","requestId":"r","message":{"id":"\#(id)","stop_reason":"end_turn","usage":{"input_tokens":\#(tokens),"output_tokens":0},"content":[]}}"#
    }

    private func shares(_ spending: AgentSpending?) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: (spending?.shares ?? []).map { ($0.id, $0.part) })
    }

    @Test func sharesCountOnlyTheRunningLimitAndEveryAnswerOnce() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        // Began at 09:00, and ends at 14:00.
        let limits = #"{"five_hour":{"used_percentage":90,"resets_at":\#(agentStamp("2026-01-07T14:00:00Z").timeIntervalSince1970)}}"#
        try Data(limits.utf8).write(to: fixture.paths.claudeLimits)
        let site = claude("11:00:00", "b", folder: "/w/site", tokens: 300)
        try fixture.write([claude("08:59:00", "a", folder: "/w/site", tokens: 9_000), site], to: fixture.file(.claude, "-w-site/one.jsonl"), modifiedBy: -60)
        // A copied session repeats the lines of the first.
        try fixture.write([site, claude("11:30:00", "c", folder: "/w/site", tokens: 300)], to: fixture.file(.claude, "-w-site/two.jsonl"), modifiedBy: -30)
        try fixture.write([claude("11:40:00", "d", folder: "/w/app", tokens: 200)], to: fixture.file(.claude, "-w-app/three.jsonl"))
        let spending = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar, sources: [.claude])[.claude]?.spending
        #expect(spending?.isLimit == true && spending?.since == agentStamp("2026-01-07T09:00:00Z"))
        #expect(shares(spending) == ["site": 0.75, "app": 0.25] && spending?.shares.first?.project == "site")
    }

    @Test func withoutALimitTheDayCounts() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        try fixture.write([claude("00:10:00", "a", folder: "/w/site", tokens: 100)], to: fixture.file(.claude, "-w-site/one.jsonl"))
        let spending = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar, sources: [.claude])[.claude]?.spending
        #expect(spending?.isLimit == false && spending?.since == agentStamp("2026-01-07T00:00:00Z") && shares(spending) == ["site": 1])
    }

    /// Codex forks repeat old rows, and helpers have logs of their own.
    @Test func codexSharesFollowTheFirstLog() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        func meta(_ id: String, _ folder: String) -> String {
            #"{"timestamp":"2026-01-07T10:00:00Z","type":"session_meta","payload":{"id":"\#(id)","cwd":"\#(folder)"}}"#
        }
        func count(_ time: String, total: Int) -> String {
            #"{"timestamp":"2026-01-07T\#(time)Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"output_tokens":0},"last_token_usage":{"input_tokens":100,"output_tokens":0}}}}"#
        }
        try fixture.write([meta("a", "/w/site"), count("10:01:00", total: 100), count("10:02:00", total: 200)], to: fixture.file(.codex, "a.jsonl"), modifiedBy: -60)
        try fixture.write([meta("b", "/w/app"), count("10:01:00", total: 100), count("10:02:00", total: 200), count("10:03:00", total: 300), count("10:04:00", total: 400)],
                          to: fixture.file(.codex, "b.jsonl"))
        let spending = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar, sources: [.codex])[.codex]?.spending
        #expect(shares(spending) == ["site": 0.5, "app": 0.5])
    }

    @Test func aLongListEndsInOneLineForTheRest() {
        let spending = AgentSpending(since: .now, isLimit: true, tokens: [("a", 50), ("b", 20), (nil, 15), ("d", 10), ("e", 5)])
        #expect(spending.rows(4).map(\.name) == ["a", "b", "Unknown folder", "2 more"])
        #expect(abs(spending.rows(4).reduce(0) { $0 + $1.part } - 1) < 1e-9 && spending.rows(5).count == 5)
        #expect(AgentSpending(since: .now, isLimit: true, tokens: [("a", 0)]).shares.isEmpty)
    }

    // MARK: Going on

    @Test func aSessionKeepsTheFolderItBeganIn() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let id = "0b5c1a52-0000-4000-8000-0123456789ab"
        try fixture.write([claude("11:50:00", "a", folder: "/w/my site", tokens: 1), claude("11:51:00", "b", folder: "/w/my site/packages/ui", tokens: 1)],
                          to: fixture.file(.claude, "-w-my-site/\(id).jsonl"))
        let snapshot = try #require(await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar, sources: [.claude])[.claude])
        #expect(snapshot.runs.first?.resumeCommand == "cd '/w/my site' && claude --resume \(id)")
        #expect(snapshot.session?.project == "my site" && shares(snapshot.spending) == ["my site": 1])
    }

    @Test func codexIsNamedByItsOwnSession() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let id = "0b5c1a52-0000-4000-8000-0123456789ab"
        try fixture.write([#"{"timestamp":"2026-01-07T10:00:00Z","type":"session_meta","payload":{"id":"\#(id)","cwd":"/w/site"}}"#,
                           #"{"timestamp":"2026-01-07T10:00:00Z","type":"event_msg","payload":{"type":"task_started"}}"#], to: fixture.file(.codex, "rollout-x.jsonl"))
        let run = await fixture.reader.refresh(now: fixture.now, calendar: fixture.calendar, sources: [.codex])[.codex]?.runs.first
        #expect(run?.resumeCommand == "cd '/w/site' && codex resume \(id)")
    }

    /// Logs are written by others, and this text ends up in a terminal.
    @Test func nothingFromALogBecomesACommand() {
        func command(_ folder: String?, _ session: String?) -> String? {
            AgentRun(id: "a", source: .claude, turn: AgentTurn(.began, at: .now), lastWrite: .now, folder: folder, session: session).resumeCommand
        }
        #expect(command("/w/it's; rm -rf $HOME", "abcdefgh") == #"cd '/w/it'\''s; rm -rf $HOME' && claude --resume abcdefgh"#)
        #expect(command("/w/a\nrm", "abcdefgh") == nil && command("w/a", "abcdefgh") == nil && command(nil, "abcdefgh") == nil)
        for session in ["abcdefgh; ls", "--dangerous", "abc", "abcdefgh\n", "$(ls)abcdefgh"] { #expect(command("/w", session) == nil) }
    }

    /// An accent after a quote makes both one character for Swift, but never for a shell.
    @Test(arguments: ["it's", "'\u{301}", "a'\u{301}; touch ran; '\u{301}b", "$(touch ran)", "`touch ran`", "a \"b\" \\", "''", "!!", "\u{2028}touch ran", "e\u{301}'\u{FE0F}$(touch ran)"])
    func aShellTakesEveryFolderAsItIsNamed(name: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "jpy-resume-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let run = AgentRun(id: "a", source: .claude, turn: AgentTurn(.began, at: .now), lastWrite: .now, folder: "/" + name, session: "abcdefgh")
        let place = try #require(run.resumeCommand?.replacing(" && claude --resume abcdefgh", with: "").dropFirst(3))
        for shell in ["/bin/sh", "/bin/zsh"] {
            let process = Process(), output = Pipe()
            process.executableURL = URL(filePath: shell)
            process.arguments = shell == "/bin/zsh" ? ["-f", "-c", "printf %s \(place)"] : ["-c", "printf %s \(place)"]
            process.currentDirectoryURL = root
            (process.standardOutput, process.standardError) = (output, FileHandle.nullDevice)
            try process.run()
            let said = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            #expect(said == Data(("/" + name).utf8), "\(shell)")
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty, "Something ran")
    }

    /// The first look stays quick. Names of older sessions come with the next.
    @Test func theWholeDayIsListedAfterARestart() async throws {
        let fixture = try AgentFixture()
        defer { fixture.remove() }
        let paths = fixture.paths(store: fixture.root.appending(path: "tokens"))
        try fixture.write([claude("04:00:00", "a", folder: "/w/site", tokens: 1)], to: fixture.file(.claude, "-w-site/one.jsonl"), modifiedBy: -8 * 3_600)
        try fixture.write([claude("11:59:00", "b", folder: "/w/app", tokens: 1)], to: fixture.file(.claude, "-w-app/two.jsonl"))
        _ = await AgentsReader(paths: paths).refresh(now: fixture.now, calendar: fixture.calendar)
        let again = AgentsReader(paths: paths)
        _ = await again.refresh(now: fixture.now, calendar: fixture.calendar)
        let runs = await again.refresh(now: fixture.now, calendar: fixture.calendar)[.claude]?.runs ?? []
        #expect(AgentRun.ordered(runs, at: fixture.now).map(\.project) == ["app", "site"])
    }
}
