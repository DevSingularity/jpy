import Foundation
import Testing
@testable import JPYKit

struct AgentSessionsTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ kind: AgentEvent.Kind, _ session: String = "a", tool: AgentTool = .claude, folder: String? = nil, command: String? = nil) -> AgentEvent {
        var event = AgentEvent(tool: tool, kind: kind, session: session)
        event.folder = folder ?? "/work/\(session)"
        event.call = command.map { AgentEvent.call("Bash", input: ["command": $0]) }
        return event
    }

    private func states(_ sessions: AgentSessions, at now: Date? = nil) -> [AgentRow.State] {
        AgentRow.list([], live: Array(sessions.all.values), at: now ?? start).map(\.state)
    }

    @Test func followsATurnFromPromptToDone() {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.sessionStart), now: start)
        #expect(states(sessions) == [.ready])
        _ = sessions.apply(event(.prompt), now: start)
        _ = sessions.apply(event(.sessionStart), now: start + 5)
        #expect(states(sessions) == [.working])
        _ = sessions.apply(event(.stop), now: start + 90)
        _ = sessions.apply(event(.toolDone, command: "late"), now: start + 91)
        #expect(states(sessions) == [.done])
        _ = sessions.apply(event(.stopFailure), now: start + 92)
        #expect(states(sessions) == [.stopped])
        _ = sessions.apply(event(.sessionEnd), now: start + 95)
        #expect(sessions.isEmpty)
    }

    /// Helpers of one session can work elsewhere and report while a question is open.
    @Test func aQuestionKeepsTheFolderItWasAskedIn() {
        var sessions = AgentSessions()
        let asks = sessions.apply(event(.permission, folder: "/work/scratch", command: "rm -rf build"), now: start)
        let other = sessions.apply(event(.toolDone, folder: "/work/elsewhere", command: "ls"), now: start + 1)
        #expect(asks && !other)
        #expect(sessions.waiting.map(\.project) == ["scratch"])
        _ = sessions.apply(event(.toolDone, folder: "/work/elsewhere", command: "rm -rf build"), now: start + 2)
        #expect(sessions.waiting.isEmpty && sessions[event(.stop).id]?.project == "elsewhere")
    }

    @Test func terminalAnswersClearOnlyTheirOwnQuestion() {
        var sessions = AgentSessions()
        let id = event(.stop).id
        for (offset, command) in ["one", "two", "two"].enumerated() { _ = sessions.apply(event(.permission, command: command), now: start + Double(offset)) }
        _ = sessions.apply(event(.toolDone, command: "three"), now: start + 3)
        #expect(sessions[id]?.questions.count == 3)
        _ = sessions.apply(event(.toolDone, command: "two"), now: start + 4)
        #expect(sessions[id]?.questions.map(\.call) == [event(.stop, command: "one").call, event(.stop, command: "two").call])
        _ = sessions.apply(event(.interrupt), now: start + 5)
        #expect(states(sessions) == [.ready])
    }

    @Test func afterALookItNoLongerClaimsToWait() {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.permission, command: "make"), now: start)
        sessions.markSeen(event(.stop).id)
        let row = AgentRow.list([], live: Array(sessions.all.values), at: start + 300)[0]
        #expect(sessions.waiting.isEmpty && row.status(at: start + 300) == "Asked 5m ago")
        _ = sessions.apply(event(.permission, command: "make test"), now: start + 310)
        #expect(states(sessions) == [.waiting])
        _ = sessions.apply(event(.stop), now: start + 400)
        #expect(states(sessions) == [.done])
    }

    @Test func notificationsCoverQuestionsWithoutARequest() {
        var sessions = AgentSessions()
        var note = event(.notification)
        note.notification = "permission_prompt"
        let first = sessions.apply(note, now: start), second = sessions.apply(note, now: start + 1)
        #expect(first && !second)
        _ = sessions.apply(event(.toolDone, command: "ls"), now: start + 2)
        #expect(states(sessions) == [.working])
        note.notification = "idle_prompt"
        _ = sessions.apply(note, now: start + 90)
        #expect(states(sessions) == [.ready])
    }

    @Test func aTurnThatWaitsForItsHelpersIsNotDone() {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.prompt), now: start)
        var stop = event(.stop)
        stop.background = ["shell", "subagent"]
        _ = sessions.apply(stop, now: start + 100)
        #expect(states(sessions) == [.working])
        stop.background = ["shell"]
        _ = sessions.apply(stop, now: start + 200)
        #expect(states(sessions) == [.done])
    }

    @Test func logsAndHooksShareOneList() {
        func run(_ session: String, _ source: AgentSource, quiet: Bool = false) -> AgentRun {
            AgentRun(id: "log of \(session)", source: source, project: "logged", turn: AgentTurn(quiet ? .answered(nil) : .began, at: start), lastWrite: start, session: session)
        }
        var sessions = AgentSessions()
        _ = sessions.apply(event(.prompt, "both"), now: start)
        _ = sessions.apply(event(.permission, "both"), now: start + 9)
        _ = sessions.apply(event(.permission, "early"), now: start + 8)
        _ = sessions.apply(event(.stop, "old"), now: start - 7_200)
        let runs = [run("both", .claude), run("both", .codex), run("logged", .claude, quiet: true)]
        let rows = AgentRow.list(runs, live: Array(sessions.all.values), at: start + 30)
        #expect(rows.map(\.id.session) == ["early", "both", "both", "logged", "old"])
        #expect(rows.map(\.id.tool) == [.claude, .claude, .codex, .claude, .claude])
        #expect(rows.map(\.state) == [.waiting, .waiting, .working, .quiet, .done] && rows.map(\.isLive) == [true, true, false, false, true])
        #expect(AgentRow.list(runs, live: [], at: start + 30).map(\.state) == [.working, .working, .quiet])
    }

    /// Logs know the login, where a session began and how to go on. Hooks know what it does now.
    @Test func aLiveSessionKeepsWhatItsLogKnows() {
        let work = AgentSource(tool: .codex, folder: "/Users/a/.codex-work"), session = "0199a1b2-aaaa-7bbb-8ccc-123456789abc"
        let run = AgentRun(id: "9f3c", source: work, turn: AgentTurn(.answered(nil), at: start), lastWrite: start, folder: "/work/start", session: session)
        var copied = run
        (copied.lastWrite, copied.turn) = (start - 50, AgentTurn(.answered(nil), at: start - 50))
        let logged = AgentRow.list([copied, run], live: [], at: start + 90)
        #expect(logged.map(\.since) == [start] && logged[0].resumeCommand?.hasSuffix("codex resume \(session)") == true)
        var sessions = AgentSessions()
        _ = sessions.apply(event(.stop, session, tool: .codex, folder: "/work/start/deeper"), now: start + 80)
        let live = AgentRow.list([run], live: Array(sessions.all.values), at: start + 90)
        #expect(live.map(\.state) == [.done] && live[0].source == work && live[0].folder == "/work/start")
        #expect(live[0].resumeCommand == nil, "it is still open in a terminal")
        for folder in ["", "relative", "/work/a\nb"] {
            var odd = AgentSessions()
            var event = event(.prompt)
            event.folder = folder
            _ = odd.apply(event, now: start)
            #expect(AgentRow.list([], live: Array(odd.all.values), at: start)[0].folder == nil)
        }
    }

    @Test func endedAndForgottenSessionsLeave() {
        var sessions = AgentSessions()
        var asking = event(.permission, "gone", command: "a")
        asking.host = AgentHost(ancestors: [50, 40], owner: 40)
        _ = sessions.apply(asking, now: start)
        sessions.processEnded(40)
        #expect(sessions.isEmpty)
        for index in 0..<60 { _ = sessions.apply(event(.permission, "\(index)"), now: start + Double(index)) }
        for _ in 0..<60 { _ = sessions.apply(event(.permission, "59"), now: start + 60) }
        #expect(sessions.all.count == AgentSessions.limit && sessions.all.values.allSatisfy { $0.questions.count <= AgentSessions.limit })
        _ = sessions.apply(event(.prompt, "next day"), now: start + 86_400)
        #expect(sessions.all.count == 1)
    }

    @Test func eventsNeedTheirDocumentedFields() throws {
        func parse(_ text: String) -> AgentEvent? { AgentEvent(tool: .claude, json: Data(text.utf8)) }
        #expect(parse("[]") == nil)
        #expect(parse(#"{"hook_event_name":"Stop"}"#) == nil)
        #expect(parse(#"{"hook_event_name":"Other","session_id":"a"}"#) == nil)
        let asked = try #require(parse(#"{"hook_event_name":"PermissionRequest","session_id":"a","cwd":"/w","tool_name":"Bash","tool_input":{"timeout":5,"command":"ls"}}"#))
        let done = try #require(parse(#"{"hook_event_name":"PostToolUse","session_id":"a","tool_name":"Bash","tool_input":{"command":"ls","timeout":5}}"#))
        #expect(asked.call != nil && asked.call == done.call)
    }

    /// What Codex 0.177 and Claude Code 2.1.358 really send: one says why only when it asks, the other adds the choice to the answer.
    @Test(arguments: [
        (#""tool_name":"Bash","tool_input":{"command":"touch a","description":"May I?"}"#, #""tool_name":"Bash","tool_input":{"command":"touch a"}"#),
        (#""tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which?"}]}"#,
         #""tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which?"}],"answers":{"Which?":"A"},"annotations":{}}"#),
    ]) func anAnsweredQuestionNoLongerWaits(asked: String, done: String) throws {
        var sessions = AgentSessions()
        for (kind, call) in [("PermissionRequest", asked), ("PostToolUse", done)] {
            let json = #"{"hook_event_name":"\#(kind)","session_id":"a","cwd":"/w/site",\#(call)}"#
            _ = sessions.apply(try #require(AgentEvent(tool: .codex, json: Data(json.utf8))), now: start)
        }
        #expect(states(sessions) == [.working])
    }

    /// The last hook starts a hundredth of a second before the one that says goodbye, and nothing keeps them in order.
    @Test func aLateReportDoesNotBringASessionBack() {
        var sessions = AgentSessions()
        for kind in [AgentEvent.Kind.prompt, .sessionEnd, .stop, .permission] {
            let asks = sessions.apply(event(kind), now: start)
            #expect(!asks)
        }
        #expect(sessions.isEmpty)
        // Resumed, it keeps its number.
        _ = sessions.apply(event(.prompt), now: start + 60)
        _ = sessions.apply(event(.stop), now: start + 90)
        #expect(states(sessions) == [.done])
    }

    /// A command could pretend to be a line of jpy, so none is kept, let alone shown.
    @Test func commandsPromptsAndRepliesAreDropped() throws {
        let secret = "folder: ~/safe-SECRET"
        var sessions = AgentSessions()
        for kind in ["PermissionRequest", "UserPromptSubmit", "Stop"] {
            let json = ["hook_event_name": kind, "session_id": "a", "cwd": "/w/site", "tool_name": "Bash", "prompt": secret, "last_assistant_message": secret,
                        "tool_input": ["command": "ls\n\(secret)"]] as [String: Any]
            let event = try #require(AgentEvent(tool: .claude, json: JSONSerialization.data(withJSONObject: json)))
            _ = sessions.apply(event, now: start)
            #expect(!"\(event)\(sessions)".contains("SECRET"))
        }
    }

    @Test func namesShowWhatWouldBeInvisible() {
        #expect(UntrustedText.name("a\u{FFFC}b\u{2800}") == #"a\u{FFFC}b\u{2800}"#)
        #expect(UntrustedText.name(String(repeating: "x", count: 100_000)).count == 60)
    }

    @Test func hostsAcceptOnlyWellFormedNames() {
        let id = "w0t1p0:8E0A3F5C-1B2C-4D5E-8F90-123456789ABC"
        #expect(AgentHost(iTermSession: id, bundle: "com.apple.Terminal").iTermSession == id)
        #expect(AgentHost(iTermSession: id + "&x=1").iTermSession == nil)
        #expect(AgentHost(bundle: "../x").bundle == nil)
        #expect(AgentHost.caller(getpid(), iTermSession: nil, bundle: nil).isKnown)
    }

    @Test func durationsReadShort() {
        #expect([5, 60, 3_599, 7_380].map { AgentDuration.text(from: start, to: start + $0) } == [nil, "1m", "59m", "2h 3m"])
    }
}
