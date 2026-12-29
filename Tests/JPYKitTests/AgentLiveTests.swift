import Darwin
import Foundation
import Testing
@testable import JPYKit

/// Runs the real script against a real socket, both in a temporary folder.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct AgentLiveTests {
    @MainActor private final class Stage {
        let helper = AgentHelper(folder: URL(fileURLWithPath: "/tmp/jpy-\(UUID().uuidString.prefix(8))"))
        var options = AgentsOptions()
        var front: pid_t?
        var alerts: [AgentAlert] = []
        var sounds = 0
        private(set) var live: AgentLive!

        init() {
            options.followsSessions = true
            var around = AgentLive.Surroundings()
            around.frontApp = { [unowned self] in front }
            around.appOf = { _ in 42 }
            around.show = { _ in }
            around.playSound = { [unowned self] in sounds += 1 }
            live = AgentLive(helper: helper, surroundings: around)
            live.options = { [unowned self] in options }
            live.announce = { [unowned self] in alerts.append($0) }
        }

        func end() {
            live.stop()
            try? FileManager.default.removeItem(at: helper.folder)
        }

        /// What the tool would read back.
        func run(_ json: String, tool: String = "claude", process: Process = Process()) async throws -> String {
            let input = Pipe(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", helper.command(for: .claude).replacingOccurrences(of: " claude ", with: " \(tool) ")]
            process.standardInput = input
            process.standardOutput = output
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
                process.terminationHandler = { _ in done.resume() }
                do {
                    try process.run()
                    DispatchQueue.global().async {
                        try? input.fileHandleForWriting.write(contentsOf: Data(json.utf8))
                        try? input.fileHandleForWriting.close()
                    }
                } catch { done.resume(throwing: error) }
            }
            #expect(process.terminationReason == .uncaughtSignal || process.terminationStatus == 0)
            return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }
    }

    private func ask(_ command: String = "ls", session: String = "s") -> String {
        #"{"session_id":"\#(session)","cwd":"/work/site","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"\#(command)"}}"#
    }

    private func behavior(_ output: String) throws -> String? {
        let object = try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: [String: Any]]
        return (object?["hookSpecificOutput"]?["decision"] as? [String: String])?["behavior"]
    }

    @Test(arguments: [true, false]) func answersReachTheTool(allow: Bool) async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.live.start()
        #expect(stage.live.isListening)
        async let output = stage.run(ask())
        try await eventually("the question arrives") { stage.live.questions.first?.question.canAnswer == true }
        #expect(stage.live.compact?.needsAttention == true)
        #expect(stage.live.compact?.leading == "site" && stage.live.compact?.text == "waiting")
        stage.live.answer(stage.live.questions[0].question, allow: allow)
        #expect(try behavior(await output) == (allow ? "allow" : "deny"))
        #expect(stage.live.questions.isEmpty && stage.live.compact == nil)
    }

    @Test func theTerminalAsksWhenJpyCannotOrWillNotAnswer() async throws {
        let stage = Stage()
        defer { stage.end() }
        #expect(try await stage.run(ask()) == "", "script missing")
        try stage.helper.install()
        #expect(try await stage.run(ask()) == "", "nobody listens")
        stage.live.start()
        #expect(try await stage.run("not json") == "")
        #expect(try await stage.run(ask(), tool: "other") == "")
        #expect(stage.live.sessions.isEmpty)
        stage.options.answerSeconds = 0
        #expect(try await stage.run(ask()) == "")
        #expect(stage.live.questions.count == 1 && !stage.live.questions[0].question.canAnswer)
        stage.options.answerSeconds = 20
        stage.front = 42
        #expect(try await stage.run(ask(session: "front")) == "")
        chmod(stage.helper.folder.path, 0o755)
        #expect(try await stage.run(ask(session: "open folder")) == "")
        #expect(stage.live.questions.count == 2)
    }

    @Test func waitingEndsAfterItsTimeAndWhenTheTerminalComesForward() async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.live.start()
        stage.options.answerSeconds = 1
        #expect(try await stage.run(ask()) == "")
        #expect(stage.live.questions.count == 1 && !stage.live.questions[0].question.canAnswer)
        stage.options.answerSeconds = 60
        async let output = stage.run(ask(session: "second"))
        try await eventually("the second question arrives") { stage.live.questions.last?.question.canAnswer == true }
        stage.live.appCameToFront(42)
        #expect(try await output == "")
        stage.live.questions.forEach { stage.live.show($0.session) }
        #expect(stage.live.questions.count == 2 && stage.live.compact == nil)
    }

    @Test func aToolThatStopsWaitingClearsTheQuestion() async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.live.start()
        let process = Process()
        // The script itself, so the signal reaches it as a tool's cancel would.
        async let output = stage.run(ask(), process: process)
        try await eventually("the question arrives") { !stage.live.questions.isEmpty }
        let script = Process()
        script.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        script.arguments = ["-TERM", "-f", stage.helper.script.path]
        try script.run()
        #expect(try await output == "")
        try await eventually("the question leaves") { stage.live.questions.isEmpty }
        #expect(stage.live.sessions.ordered.map(\.state) == [.working])
    }

    @Test func largeRequestsArriveButOnlyTheTerminalAnswers() async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.live.start()
        #expect(try await stage.run(ask(String(repeating: "x", count: 1_000_000))) == "")
        #expect(stage.live.questions.count == 1 && !stage.live.questions[0].question.canAnswer)
        #expect(try await stage.run(ask(String(repeating: "x", count: 4_300_000), session: "too big")) == "")
        #expect(stage.live.questions.count == 1)
    }

    @Test func socketIsPrivateAndDropsNoise() async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.live.start()
        var info = stat()
        #expect(stat(stage.helper.folder.path, &info) == 0 && info.st_mode & 0o777 == 0o700)
        #expect(stat(stage.helper.socket.path, &info) == 0 && info.st_mode & 0o777 == 0o600)
        let second = AgentLive(helper: stage.helper)
        second.start()
        #expect(!second.isListening && second.problem != nil)
        let path = stage.helper.socket.path
        for noise in [String(repeating: "x", count: 5_000), "jpy1 claude 99999999 - -\n", "jpy1 claude 3 - -\n{}\n\n\n", "jpy1 claude 50 - -\nshort"] {
            let isClosed = await Task.detached { Self.send(noise, to: path) }.value
            #expect(isClosed)
        }
        #expect(stage.live.sessions.isEmpty)
        stage.live.stop()
        #expect(stat(stage.helper.socket.path, &info) != 0)
    }

    @Test func aHoldThatComesTooLateIsReported() async {
        let late = await withCheckedContinuation { done in
            let socket = AgentSocket(path: "/tmp/unused", received: { _, _ in }, left: { id, wasWaiting in done.resume(returning: (id, wasWaiting)) })
            socket.reply(.allow, to: 8)
            socket.reply(.hold(20), to: 9)
        }
        #expect(late == (9, false))
    }

    /// True when the other side hangs up without a word.
    private nonisolated static func send(_ text: String, to path: String) -> Bool {
        let file = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(file) }
        var on: Int32 = 1
        setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(file, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return false }
        _ = write(file, text, text.utf8.count)
        var byte: UInt8 = 0
        return read(file, &byte, 1) <= 0
    }

    @Test func finishedAlertsAreRareAndQuiet() {
        let stage = Stage()
        defer { stage.end() }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func turn(_ session: String, seconds: Double, ends: AgentEvent.Kind = .stop) {
            var event = AgentEvent(tool: .claude, kind: .prompt, session: session)
            event.folder = "/work/\(session)"
            stage.live.receive(event, connection: 1, now: start)
            event.kind = ends
            stage.live.receive(event, connection: 2, now: start + seconds)
        }
        turn("short", seconds: 50)
        #expect(stage.alerts.isEmpty)
        turn("long", seconds: 61)
        turn("broken", seconds: 90, ends: .stopFailure)
        #expect(stage.alerts.map(\.event.text) == ["long done", "broken stopped"] && stage.sounds == 0)
        stage.options.playsSound = true
        turn("loud", seconds: 90)
        #expect(stage.sounds == 1)
        stage.options.announcesFinish = false
        turn("off", seconds: 90)
        #expect(stage.alerts.count == 3 && stage.sounds == 1)
    }

    @Test func listensOnlyWhileSomethingShowsIt() async throws {
        let helper = AgentHelper(folder: URL(fileURLWithPath: "/tmp/jpy-\(UUID().uuidString.prefix(8))"))
        let root = FileManager.default.temporaryDirectory.appending(path: "jpy-none-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: helper.folder) }
        let preferences = Preferences(defaults: nil)
        let paths = AgentPaths(codex: root, claude: root, claudeLimits: root)
        let model = AgentsModel(preferences: preferences, reader: AgentsReader(paths: paths), live: AgentLive(helper: helper))
        model.start()
        #expect(!model.live.isListening && !FileManager.default.fileExists(atPath: helper.folder.path))
        preferences.values.agentsOptions.followsSessions = true
        try await eventually("turning it on listens") { model.live.isListening }
        preferences.values.setShowsWhileClosed(.agents, false)
        try await eventually("nothing shows it") { !model.live.isListening }
        model.setVisible(true)
        #expect(model.live.isListening)
        model.setVisible(false)
        #expect(!model.live.isListening)
        model.stop()
    }

    @Test func olderSavedOptionsKeepTheirValuesAndGetSafeDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "jpy-agents-\(UUID().uuidString)"))
        let saved = #"{"agentsOptions":{"tools":["claude"],"compact":"both","hero":"tokens","showsPace":false,"lowLimitPercent":5,"showsProject":false,"warnsAboutLimits":false}}"#
        defaults.set(Data(saved.utf8), forKey: Preferences.key)
        let options = Preferences(defaults: defaults).values.agentsOptions
        #expect(options.tools == [.claude] && options.hero == .tokens && options.lowLimitPercent == 5)
        #expect(!options.followsSessions && !options.playsSound && options.leavesFrontTerminal && options.answerSeconds == 20)
    }
}
