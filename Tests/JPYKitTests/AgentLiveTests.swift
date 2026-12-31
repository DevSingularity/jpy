import Darwin
import Foundation
import Testing
@testable import JPYKit

/// Runs the real script against a real socket, both in a temporary folder.
@MainActor @Suite(.timeLimit(.minutes(5)))
struct AgentLiveTests {
    @MainActor private final class Stage {
        let helper = AgentHelper(folder: URL(fileURLWithPath: "/tmp/jpy-\(UUID().uuidString.prefix(8))"))
        var options = AgentsOptions()
        var front: pid_t?
        var sounds = 0
        var shown = 0
        /// How long the script itself ran. A busy test process can wait much longer for its turn.
        private(set) var lasted = Duration.zero
        private(set) var live: AgentLive!

        init() {
            options.followsSessions = true
            var around = AgentLive.Surroundings()
            around.frontApp = { [unowned self] in front }
            around.appOf = { _ in 42 }
            around.show = { [unowned self] _ in shown += 1; return shown == 1 }
            around.playSound = { [unowned self] in sounds += 1 }
            live = AgentLive(helper: helper, surroundings: around)
            live.options = { [unowned self] in options }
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
            lasted = try await withCheckedThrowingContinuation { (done: CheckedContinuation<Duration, any Error>) in
                let start = ContinuousClock.now
                process.terminationHandler = { _ in done.resume(returning: ContinuousClock.now - start) }
                do {
                    try process.run()
                    DispatchQueue.global().async {
                        // The script may give up before it has read everything.
                        signal(SIGPIPE, SIG_IGN)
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

    private func folder(_ live: AgentLive) -> [String?] { live.waiting.map(\.project) }

    @Test func aQuestionShowsAndTheScriptSaysNothing() async throws {
        let stage = Stage()
        defer { stage.end() }
        #expect(try await stage.run(ask()) == "", "script missing")
        try stage.helper.install()
        #expect(try await stage.run(ask()) == "", "nobody listens")
        stage.live.start()
        #expect(stage.live.isListening)
        #expect(try await stage.run(ask()) == "")
        try await eventually("the question arrives") { folder(stage.live) == ["site"] }
        #expect(stage.live.compact?.needsAttention == true && stage.live.compact?.leading == "site" && stage.live.compact?.text == "waiting")
        #expect(try await stage.run("not json") == "")
        #expect(try await stage.run(ask(session: "x"), tool: "other") == "")
        chmod(stage.helper.folder.path, 0o755)
        #expect(try await stage.run(ask(session: "open folder")) == "")
        #expect(stage.live.sessions.all.count == 1)
    }

    /// Another program of the same person can listen in jpy's place. The tool must not hear an answer from it either.
    @Test func nobodyCanAnswerThroughTheScript() async throws {
        let stage = Stage()
        defer { stage.end() }
        try stage.helper.install()
        let listening = Self.listen(at: stage.helper.socket.path)
        defer { close(listening) }
        let served = Task.detached {
            let file = accept(listening, nil, nil)
            var text = Data(), chunk = [UInt8](repeating: 0, count: 4_096)
            while !text.contains(UInt8(ascii: "}")) {
                let count = read(file, &chunk, chunk.count)
                guard count > 0 else { break }
                text.append(contentsOf: chunk[..<count])
            }
            _ = write(file, "hold 20\nallow\n", 14)
            close(file)
            return String(decoding: text, as: UTF8.self)
        }
        #expect(try await stage.run(ask()) == "")
        #expect(await served.value.contains("PermissionRequest"))
    }

    @Test func aHungAppHoldsTheScriptForSecondsOnly() async throws {
        let stage = Stage()
        defer { stage.end() }
        try stage.helper.install()
        let listening = Self.listen(at: stage.helper.socket.path)
        defer { close(listening) }
        #expect(try await stage.run(ask(String(repeating: "x", count: 500_000))) == "")
        #expect(stage.lasted < .seconds(25), "it gives up after three, plus whatever a busy Mac adds")
    }

    /// The tools wait for these two, so a jpy that hangs must not cost them anything.
    @Test func aHungAppDoesNotHoldTheEndOfASession() async throws {
        let stage = Stage()
        defer { stage.end() }
        try stage.helper.install()
        let listening = Self.listen(at: stage.helper.socket.path)
        defer { close(listening) }
        for kind in ["SessionEnd", "Interrupt"] {
            // A busy Mac can be slow once. Waiting for the hung app would take three seconds every time.
            var best = Duration.seconds(60)
            for _ in 0..<5 where best > .seconds(1) {
                #expect(try await stage.run(#"{"session_id":"s","hook_event_name":"\#(kind)"}"#) == "")
                best = min(best, stage.lasted)
            }
            #expect(best < .seconds(1), "\(kind)")
        }
    }

    /// The script has already left by then.
    @Test func theEndOfASessionStillArrives() async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.live.start()
        for round in 0..<8 {
            #expect(try await stage.run(ask(session: "s\(round)")) == "")
            try await eventually("the question arrives") { stage.live.waiting.count == 1 }
            #expect(try await stage.run(#"{"session_id":"s\#(round)","hook_event_name":"\#(round % 2 == 0 ? "SessionEnd" : "Interrupt")"}"#) == "")
            try await eventually("the end arrives") { stage.live.waiting.isEmpty }
        }
    }

    /// A tool reads what a hook prints, so the line itself throws it away, whatever is in the script's place.
    @Test func nothingTheScriptPrintsReachesTheTool() async throws {
        let stage = Stage()
        defer { stage.end() }
        try stage.helper.install()
        try Data("print 'allow'; print STDERR 'deny'; exit 2;".utf8).write(to: stage.helper.script)
        #expect(try await stage.run(ask()) == "")
    }

    /// Heard while the main thread was busy with switching it off.
    @Test func aReportOnItsWayDoesNotOutliveListening() async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.live.start()
        let process = Process(), input = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", stage.helper.command(for: .claude)]
        process.standardInput = input
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data(ask().utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        stage.live.stop()
        // Everything that was on its way to the main thread is there before this.
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        #expect(stage.live.sessions.isEmpty && stage.sounds == 0)
    }

    @Test func aCrashedAppLeavesNothingInTheWay() async throws {
        let stage = Stage()
        defer { stage.end() }
        try stage.helper.install()
        close(Self.listen(at: stage.helper.socket.path))
        #expect(try await stage.run(ask()) == "", "a socket nobody answers")
        stage.live.start()
        #expect(stage.live.isListening)
    }

    @Test func goingToTheTerminalSettlesTheClosedNotch() async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.options.playsSound = true
        func event(_ session: String) -> AgentEvent {
            var event = AgentEvent(tool: .claude, kind: .permission, session: session)
            event.folder = "/work/\(session)"
            return event
        }
        stage.live.receive(event("one"))
        #expect(stage.sounds == 1 && folder(stage.live) == ["one"])
        #expect(stage.live.show(event("one").id))
        #expect(!stage.live.show(event("gone").id))
        #expect(stage.shown == 1 && stage.live.compact == nil && stage.live.shown.count == 1)
        stage.live.receive(event("two"))
        stage.live.appCameToFront(41)
        #expect(folder(stage.live) == ["two"])
        stage.live.appCameToFront(42)
        #expect(stage.live.compact == nil)
        stage.front = 42
        stage.live.receive(event("three"))
        #expect(stage.sounds == 2 && stage.live.compact == nil, "the terminal is in front already")
        stage.front = nil
        stage.options.showsWaiting = false
        stage.live.receive(event("four"))
        #expect(stage.sounds == 2 && stage.live.compact == nil && folder(stage.live) == ["four"])
        stage.options.tools = [.codex]
        #expect(stage.live.waiting.isEmpty && stage.live.shown.isEmpty)
    }

    @Test func largeCallsArriveAndHugeOnesAreIgnored() async throws {
        let stage = Stage()
        defer { stage.end() }
        stage.live.start()
        #expect(try await stage.run(ask(String(repeating: "x", count: 1_000_000))) == "")
        try await eventually("the question arrives") { stage.live.waiting.count == 1 }
        #expect(try await stage.run(ask(String(repeating: "x", count: 4_300_000), session: "too big")) == "")
        #expect(stage.live.waiting.count == 1)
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
        #expect(stat(stage.helper.script.path, &info) == 0, "lines in the settings may still call it")
        stage.live.start()
        stage.helper.removeIfUnused(by: [])
        stage.live.stop()
        #expect(stat(stage.helper.folder.path, &info) != 0)
    }

    private nonisolated static func address(_ path: String) -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        return address
    }

    private nonisolated static func listen(at path: String) -> Int32 {
        let file = socket(AF_UNIX, SOCK_STREAM, 0)
        var on: Int32 = 1
        setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        var address = address(path)
        _ = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(file, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        Darwin.listen(file, 4)
        return file
    }

    /// True when the other side hangs up without a word.
    private nonisolated static func send(_ text: String, to path: String) -> Bool {
        let file = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(file) }
        var on: Int32 = 1
        setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        var address = address(path)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(file, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return false }
        _ = write(file, text, text.utf8.count)
        var byte: UInt8 = 0
        return read(file, &byte, 1) <= 0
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
        let defaults = MemoryDefaults()
        let saved = #"{"agentsOptions":{"tools":["claude"],"compact":"both","hero":"tokens","showsPace":false,"lowLimitPercent":5,"showsProject":false,"warnsAboutLimits":false}}"#
        defaults.set(Data(saved.utf8), forKey: Preferences.key)
        let options = Preferences(defaults: defaults).values.agentsOptions
        #expect(options.tools == [.claude] && options.hero == .tokens && options.lowLimitPercent == 5)
        #expect(!options.followsSessions && !options.playsSound && options.showsWaiting)
        #expect(!SetupFile.rules.keys.contains { $0.hasSuffix("followsSessions") }, "a setup from somebody else must not turn this on")
    }
}
