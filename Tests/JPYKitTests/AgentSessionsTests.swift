import Foundation
import Testing
@testable import JPYKit

struct AgentSessionsTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ kind: AgentEvent.Kind, _ session: String = "a", tool: AgentTool = .claude, command: String? = nil) -> AgentEvent {
        var event = AgentEvent(tool: tool, kind: kind, session: session)
        event.folder = "/work/\(session)"
        event.request = command.map { AgentRequest(name: "Bash", input: ["command": $0]) }
        return event
    }

    @Test func followsATurnFromPromptToDone() {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.sessionStart), now: start)
        #expect(sessions.ordered.map(\.state) == [.ready])
        _ = sessions.apply(event(.prompt), now: start)
        _ = sessions.apply(event(.sessionStart), now: start + 5)
        #expect(sessions.ordered.map(\.state) == [.working])
        let effects = sessions.apply(event(.stop), now: start + 90)
        guard case .finished(let session, let worked) = effects.first else { return #expect(Bool(false)) }
        #expect(session.project == "a" && worked == 90)
        _ = sessions.apply(event(.toolDone, command: "late"), now: start + 91)
        #expect(sessions.ordered.map(\.state) == [.finished])
        _ = sessions.apply(event(.sessionEnd), now: start + 95)
        #expect(sessions.isEmpty)
    }

    @Test func waitingIsNotWork() {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.prompt), now: start)
        #expect(sessions.apply(event(.permission, command: "ls"), connection: 7, now: start + 10) == [.waiting(event(.stop).id)])
        #expect(sessions.apply(event(.toolDone, command: "ls"), now: start + 70) == [.release(7)])
        guard case .finished(_, let worked) = sessions.apply(event(.stop), now: start + 80).first else { return #expect(Bool(false)) }
        #expect(worked == 20)
    }

    @Test func terminalAnswersClearOnlyTheirOwnQuestion() {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.permission, command: "one"), now: start)
        _ = sessions.apply(event(.permission, command: "two"), now: start + 1)
        _ = sessions.apply(event(.permission, command: "two"), now: start + 2)
        _ = sessions.apply(event(.toolDone, command: "three"), now: start + 3)
        #expect(sessions.questions.count == 3)
        _ = sessions.apply(event(.toolDone, command: "two"), now: start + 4)
        #expect(sessions.questions.map { $0.question.request?.fields.first?.value } == ["one", "two"])
        _ = sessions.apply(event(.interrupt), now: start + 5)
        #expect(sessions.questions.isEmpty && sessions.ordered.map(\.state) == [.ready])
    }

    @Test func notificationsCoverQuestionsWithoutARequest() {
        var sessions = AgentSessions()
        var note = event(.notification)
        note.notification = "permission_prompt"
        _ = sessions.apply(note, now: start)
        _ = sessions.apply(note, now: start + 1)
        #expect(sessions.questions.count == 1 && sessions.questions[0].question.canAnswer == false)
        _ = sessions.apply(event(.toolDone, command: "ls"), now: start + 2)
        #expect(sessions.ordered.map(\.state) == [.working])
        note.notification = "idle_prompt"
        _ = sessions.apply(note, now: start + 90)
        #expect(sessions.ordered.map(\.state) == [.ready])
    }

    @Test func aTurnThatWaitsForItsHelpersIsNotDone() {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.prompt), now: start)
        var stop = event(.stop)
        stop.background = ["shell", "subagent"]
        #expect(sessions.apply(stop, now: start + 100).isEmpty)
        #expect(sessions.ordered.map(\.state) == [.working])
        stop.background = ["shell"]
        #expect(sessions.apply(stop, now: start + 200).count == 1)
    }

    @Test func ordersByUrgencyAndKeepsToolsApart() {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.sessionStart, "ready"), now: start)
        _ = sessions.apply(event(.prompt, "same"), now: start)
        _ = sessions.apply(event(.prompt, "same", tool: .codex), now: start + 1)
        _ = sessions.apply(event(.permission, "late", command: "a"), now: start + 9)
        _ = sessions.apply(event(.permission, "early", command: "a"), now: start + 8)
        #expect(sessions.ordered.map(\.id.session) == ["early", "late", "same", "same", "ready"])
        #expect(sessions.ordered[2].id.tool == .codex)
    }

    @Test func endedAndForgottenSessionsLeave() {
        var sessions = AgentSessions()
        var asking = event(.permission, "gone", command: "a")
        asking.host = AgentHost(ancestors: [50, 40], owner: 40)
        _ = sessions.apply(asking, connection: 3, now: start)
        #expect(sessions.processEnded(40) == [.release(3)])
        #expect(sessions.isEmpty)
        for index in 0..<60 { _ = sessions.apply(event(.prompt, "\(index)"), now: start + Double(index)) }
        #expect(sessions.ordered.count == AgentSessions.limit)
        _ = sessions.apply(event(.prompt, "next day"), now: start + 86_400)
        #expect(sessions.ordered.count == 1)
    }

    @Test(arguments: [(true, 5.0, 0), (true, 21.0, 1), (false, 5.0, 1)])
    func aHookThatRanOutOfTimeLeavesTheQuestionOpen(wasWaiting: Bool, after: Double, left: Int) {
        var sessions = AgentSessions()
        _ = sessions.apply(event(.permission, command: "ls"), connection: 1, until: start + 20, now: start)
        sessions.hookLeft(1, wasWaiting: wasWaiting, now: start + after)
        #expect(sessions.questions.count == left && !sessions.questions.contains { $0.question.canAnswer })
    }

    @Test func eventsNeedTheirDocumentedFields() throws {
        func parse(_ text: String) -> AgentEvent? { AgentEvent(tool: .claude, json: Data(text.utf8)) }
        #expect(parse("[]") == nil)
        #expect(parse(#"{"hook_event_name":"Stop"}"#) == nil)
        #expect(parse(#"{"hook_event_name":"Other","session_id":"a"}"#) == nil)
        #expect(parse(#"{"hook_event_name":"PermissionRequest","session_id":"a"}"#) == nil)
        let event = try #require(parse(#"{"hook_event_name":"PermissionRequest","session_id":"a","cwd":"/w","tool_name":"Bash","tool_input":{"timeout":5,"description":"d","command":"ls","run_in_background":true}}"#))
        #expect(event.request?.fields.map(\.name) == ["command", "description", "run_in_background", "timeout"])
        #expect(event.request?.fields.map(\.value) == ["ls", "d", "true", "5"])
        let done = try #require(parse(#"{"hook_event_name":"PostToolUse","session_id":"a","tool_name":"Bash","tool_input":{"command":"ls","description":"d","run_in_background":true,"timeout":5}}"#))
        #expect(done.request?.key == event.request?.key && done.request?.fields.isEmpty == true)
    }

    @Test func onlyReadableRequestsWithAPlainAnswerCanBeAnswered() {
        #expect(AgentRequest(name: "Bash", input: ["command": "ls"]).canAnswer)
        #expect(!AgentRequest(name: "Bash", input: [String: Any]()).canAnswer)
        #expect(!AgentRequest(name: "ExitPlanMode", input: ["plan": "x"]).canAnswer)
        #expect(!AgentRequest(name: "Write", input: ["content": String(repeating: "x", count: 30_000)]).canAnswer)
    }

    @Test func hiddenCharactersBecomeVisible() {
        #expect(UntrustedText("rm \u{202E}gpj.exe\u{0}\u{1B}[2K\r\tx").string == #"rm \u{202E}gpj.exe\u{0}\u{1B}[2K\r\tx"#)
        #expect(UntrustedText("a\u{200B}b\u{A0}c\u{3164}d\u{E0041}e\u{2800}").string == #"a\u{200B}b\u{A0}c\u{3164}d\u{E0041}e\u{2800}"#)
        #expect(UntrustedText("one\ntwo é 日本").string == "one\ntwo é 日本")
        #expect(!UntrustedText("plain").hasEscapes && UntrustedText("\u{7}").hasEscapes)
        #expect(UntrustedText("a\u{301}\u{301}\u{301}\u{301}").string == "a\u{301}\u{301}" + #"\u{301}\u{301}"#)
        #expect(String(UntrustedText("rm \u{5D0}\n\u{5D1}").attributed.characters) == "\u{202D}rm \u{5D0}\u{202C}\n\u{202D}\u{5D1}\u{202C}")
    }

    @Test func namesStayShortAndOnOneLine() {
        #expect(UntrustedText.name("a\nb") == #"a\nb"#)
        #expect(UntrustedText.name("a-very-long-project-name", limit: 12) == "a-very…-name")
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
        #expect([5, 60, 3_599, 7_380].map { AgentDuration.text(from: start, to: start + $0) } == ["now", "1m", "59m", "2h 3m"])
    }
}
