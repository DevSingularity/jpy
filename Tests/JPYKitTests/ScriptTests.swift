import Darwin
import Foundation
import SwiftUI
import Testing
@testable import JPYKit

@Suite
struct ScriptTests {
    private static let environment = ["ZDOTDIR": "/dev/null", "PATH": "/usr/bin:/bin"]

    /// Without the usual limit of ten seconds, which a busy Mac can need to start a shell. The commands that wait do so for as long.
    private static func runner(_ environment: [String: String] = environment, byteLimit: Int = 16_384) -> ScriptRunner {
        ScriptRunner(timeout: .seconds(3600), byteLimit: byteLimit, environment: environment)
    }

    @Test func outputSupportsPlainTextRowsNumbersAndSafeLinks() {
        let output = ScriptOutput(
            text: "\u{001B}[32m72% used\u{001B}[0m\r\nFree | 149 GB\nPlain text\nSee https://example.com/status",
            status: .exited(0)
        )
        #expect(output.hero == "72% used")
        #expect(output.gauge == 0.72)
        #expect(output.details[0].label == "Free")
        #expect(output.details[0].value == "149 GB")
        #expect(output.details[1].label == "Plain text")
        #expect(output.firstLink?.absoluteString == "https://example.com/status")
        #expect(ScriptOutput(text: "42nd item", status: .exited(0)).gauge == nil)
        #expect(ScriptOutput(text: "file:///tmp/report", status: .exited(0)).firstLink == nil)
        #expect(ScriptOutput(text: "125 points", status: .exited(0)).gauge == 1)
        #expect(ScriptOutput(text: "-5 points", status: .exited(0)).gauge == 0)
    }

    @Test func capturesBothStreamsCapsOutputAndReportsExitStatus() async throws {
        let result = try #require(await Self.runner(byteLimit: 32).run(
            #"printf 'First line\n'; print -u2 'Problem'; print 'abcdefghijklmnopqrstuvwxyz'; exit 7"#
        ))
        #expect(result.hero == "First line")
        #expect(result.text.contains("Problem"))
        #expect(result.status == .exited(7))
        #expect(result.text.utf8.count <= 32)
        #expect(result.truncated)
    }

    @Test func timesOut() async throws {
        let result = try #require(await ScriptRunner(timeout: .milliseconds(100), environment: Self.environment).run("sleep 30"))
        #expect(result.status == .timedOut)
    }

    @Test func runsTheSavedCommandWithoutSourcingAProfile() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "print unexpected".write(to: folder.appending(path: ".zprofile"), atomically: false, encoding: .utf8)
        let runner = Self.runner(["ZDOTDIR": folder.path, "PATH": "/usr/bin:/bin"])
        let result = try #require(await runner.run("print expected"))
        #expect(result.text == "expected")
    }

    @Test(arguments: [["PATH": "/usr/bin:/bin"], [:]])
    func findsToolsFromHomebrewFirst(_ environment: [String: String]) async throws {
        let environment = environment.merging(["ZDOTDIR": "/dev/null"]) { own, _ in own }
        let result = try #require(await Self.runner(environment).run("print -r -- $PATH"))
        #expect(result.text.hasPrefix("/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin"))
    }

    @Test(arguments: [
        #"sleep 3600 & print $! > "$CHILD_PID_FILE"; wait"#,
        #"/usr/bin/perl -MPOSIX -e 'POSIX::setsid() or die $!; open my $out, ">", $ENV{CHILD_PID_FILE} or die $!; print {$out} $$; close $out; sleep 3600'; true"#,
    ])
    @MainActor func cancellationEndsTheCommandAndItsChild(_ command: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let marker = folder.appending(path: "child")
        var environment = Self.environment
        environment["CHILD_PID_FILE"] = marker.path
        let runner = Self.runner(environment)
        let run = Task { await runner.run(command) }
        defer { run.cancel() }

        try await eventually("command wrote its child PID") { FileManager.default.fileExists(atPath: marker.path) }
        var child: Int32?
        try await eventually("child PID is readable") {
            child = (try? String(contentsOf: marker, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            return child != nil
        }
        let pid = try #require(child)
        #expect(kill(pid, 0) == 0)
        run.cancel()
        #expect(await run.value == nil)
        try await eventually("the command child exited on cancellation") { kill(pid, 0) == -1 && errno == ESRCH }
    }

    /// Nobody is left to end it after a crash.
    @Test(arguments: ["print $$ > \"$PID_FILE\"; sleep 3600", "print $$ > \"$PID_FILE\"; trap '' HUP INT TERM; sleep 3600 & sleep 3600; print more"])
    func aCommandEndsWithJpyHoweverThatEnds(_ command: String) async throws {
        let marker = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        var runner = Self.runner(Self.environment.merging(["PID_FILE": marker.path]) { $1 })
        let life = LifeLine()
        runner.life = life
        let run = Task { [runner] in await runner.run(command) }
        defer { run.cancel() }
        var group: Int32?
        try await eventually("the command started") {
            group = (try? String(contentsOf: marker, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            return group != nil
        }
        life.cut()
        #expect(await run.value?.status == .exited(128 + SIGKILL))
        let pid = try #require(group)
        try await eventually("everything it started ended too") { kill(-pid, 0) == -1 && errno == ESRCH }
    }

    @Test func whatEndsACommandStaysOutOfItsWay() async throws {
        let result = try #require(await Self.runner().run("# First\nsleep 0.01 & wait; jobs; print -r -- \"$#\"\nfoo( bar"))
        #expect(result.text == "0\nzsh:3: bad pattern: foo( bar")
    }

    @Test @MainActor func loadsLegacyCommandAndKeepsExplicitRemoval() throws {
        let preferences = Preferences(defaults: nil)
        preferences.values = Preferences.decode(Data(#"{"scriptCommand":"printf old","scriptMinutes":20,"scriptOptions":{"colorsByExitStatus":false}}"#.utf8))
        let model = ScriptModel(preferences: preferences)
        #expect(model.selection?.command == "printf old")
        #expect(model.minutes == 20)
        #expect(!model.options.colorsByExitStatus)
        #expect(model.options.closed == .output)

        let selection = try #require(model.selection)
        model.remove(selection.id)
        let roundTrip = Preferences.decode(Preferences.encode(preferences.values))
        #expect(roundTrip.scriptOptions.commands == [])
        #expect(model.selection == nil)
    }

    @Test @MainActor func commandsSurviveResetAndNeverTravelWithSetups() throws {
        let sample = ScriptCommand(name: "Private", command: "printf 'private body'")
        var values = PreferenceValues()
        values.scriptOptions.commands = [sample]
        values.scriptOptions.selectedID = sample.id
        values.scriptOptions.minutes = 15
        let exported = SetupFile(Setup(name: "Work", fields: values.fields))
        #expect(exported.fields["scriptOptions.commands"] == nil)
        #expect(exported.fields["scriptOptions.selectedID"] == nil)
        #expect(exported.fields["scriptOptions.minutes"] as? Int == 15)
        values.reset(.script)
        #expect(values.scriptOptions.commands == [sample])
        #expect(values.scriptOptions.selectedID == sample.id)
        #expect(values.scriptOptions.minutes == nil)
        #expect(ActivityID.script.link == nil)
        #expect(ActivityID(link: try #require(URL(string: "jpy://open/script"))) == nil)
    }

    @Test @MainActor func describesOutputInTheComponentWindowAndOffersOneSetupAction() {
        let services = Screen.demoServices()
        TestWindows.refusesOtherProcesses
        let window = StandaloneWindow(activity: .script, isPinned: false)
        let shown = AccessibilityTree.read(StandaloneView(window: window, services: services), size: StandaloneView.size(isTall: false))
        #expect(shown.contains { $0.label == "Copy output, Disk space" && $0.value == "68% used" })
        #expect(shown.contains { $0.label == "Available" && $0.value == "152 GB" })

        let empty = ScriptModel(preferences: Preferences(defaults: nil))
        let setup = AccessibilityTree.read(ScriptView(model: empty, state: services.state, size: .half),
                                           size: CGSize(width: Theme.halfWidth, height: Theme.contentHeight))
        #expect(setup.filter { $0.role == "AXButton" }.map(\.label) == ["Choose a command"])
    }

    @Test @MainActor func onlyRunsTheSavedSelectionWhenEligibleAndUpdatesCompact() async throws {
        let preferences = Preferences(defaults: nil)
        let model = ScriptModel(preferences: preferences, runner: Self.runner())
        defer { model.stop() }
        model.start()
        model.save(ScriptCommand(name: "Disk space", command: "printf '42%% used\\nFree | 10 GB'"))
        #expect(!model.isRunning && model.output == nil)

        model.setVisible(true)
        try await eventually("command output became visible") { model.output?.hero == "42% used" }
        #expect(model.compact == nil)
        preferences.values.compactOrder = [.script]
        #expect(model.compact?.progress == 0.42)
        preferences.values.scriptOptions.closed = .exitStatus
        #expect(model.compact?.text == "Ready")

        model.save(ScriptCommand(name: "Status", command: "printf hello; exit 3"))
        try await eventually("selected command replaced the output") { model.output?.status == .exited(3) }
        #expect(model.compact?.text == "Exit 3")
        preferences.values.compactOrder = []
        model.setVisible(false)
        model.runAgain()
        #expect(model.compact == nil && !model.isRunning)
    }

    /// Half a page runs one, a whole page up to four, and closed only those that could need somebody.
    @Test @MainActor func onlyWhatCanBeSeenRuns() async throws {
        let preferences = Preferences(defaults: nil), model = ScriptModel(preferences: preferences, runner: Self.runner())
        defer { model.stop() }
        let commands = (1...5).map { ScriptCommand(name: "\($0)", command: $0 == 3 ? #"print '{"card":1,"value":"3","attention":true}'"# : "print \($0)") }
        preferences.values.scriptOptions.commands = commands
        preferences.values.scriptOptions.selectedID = commands[4].id
        func answers() -> [String] { commands.compactMap { model.output(of: $0)?.shown.value } }

        model.setVisible(true)
        try await eventually("the chosen one ran") { answers() == ["5"] }
        #expect(model.panes(.half).map(\.title) == ["5"] && model.nextPane?.title == "1")
        #expect(model.panes(.full).map(\.title) == ["1", "2", "3", "5"], "The chosen one is always there.")
        model.appeared(.full)
        try await eventually("all four ran") { answers() == ["1", "2", "3", "5"] }
        #expect(model.compact == nil)

        preferences.values.compactOrder = [.script]
        #expect(model.compact?.text == "3" && model.compact?.needsAttention == true, "The one that needs somebody comes before the chosen one.")
        model.showNext()
        #expect(model.selection?.title == "1")
    }

    @Test @MainActor func aCommandOnAPageNobodySeesIsFollowedOnlyWhenItPrintsACard() async throws {
        let preferences = Preferences(defaults: nil), model = ScriptModel(preferences: preferences, runner: Self.runner())
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { model.stop(); try? FileManager.default.removeItem(at: folder) }
        let calm = ScriptCommand(name: "Calm", command: "print fine"), news = ScriptCommand(name: "News", command: "cat '\(folder.path)/card'; true")
        try Data(#"{"card":1,"value":"Down","attention":true}"#.utf8).write(to: folder.appending(path: "card"))
        preferences.values.scriptOptions.commands = [calm, news]
        preferences.values.compactOrder = [.script]
        model.start()
        try await eventually("the other one is heard") { model.compact?.text == "Down" }
        #expect(model.compact?.leading == "News" && model.output(of: calm)?.text == "fine")
    }

    @Test @MainActor func eachCommandCanHaveItsOwnInterval() throws {
        let saved = Data(#"{"scriptOptions":{"commands":[{"id":"6F1B0E52-1111-4222-8333-444455556666","name":"Old","command":"print old"}],"minutes":15}}"#.utf8)
        let preferences = Preferences(defaults: nil)
        preferences.values = Preferences.decode(saved)
        let model = ScriptModel(preferences: preferences)
        let old = try #require(model.commands.first)
        #expect(old.minutes == nil && model.minutes(of: old) == 15 && !model.options.showsProgress)
        model.save(ScriptCommand(name: "Often", command: "print new", minutes: 1))
        let again = Preferences.decode(Preferences.encode(preferences.values)).scriptOptions.commands
        #expect(again?.map(\.minutes) == [nil, 1])
        #expect(model.minutes(of: ScriptCommand(name: "", command: "", minutes: 0)) == 1)
    }

    @Test @MainActor func aRunThatWasCutOffDoesNotCount() async throws {
        let run = ScriptRun(source: "sleep 0.2; print done", runner: Self.runner())
        run.follow(every: 60)
        try await eventually("it started") { run.isRunning }
        run.stop()
        #expect(!run.isRunning)
        run.follow(every: 60)
        try await eventually("it ran again at once") { run.output?.text == "done" }
        run.stop()
    }

    /// A shared setup must not make jpy read files.
    @Test func progressIsNeverSwitchedOnByASetup() throws {
        var values = PreferenceValues()
        values.scriptOptions.showsProgress = true
        #expect(SetupFile(Setup(name: "Work", fields: values.fields)).fields["scriptOptions.showsProgress"] == nil)
    }

    @Test @MainActor func demoNeverRunsConfiguredCommand() async throws {
        let preferences = Preferences(defaults: nil)
        let model = ScriptModel(preferences: preferences, runner: Self.runner())
        preferences.values.compactOrder = [.script]
        model.save(ScriptCommand(name: "My command", command: "printf other"))
        model.loadDemo()
        model.start()
        model.setVisible(true)
        model.runAgain()
        #expect(model.output == .demo && !model.isRunning)
        #expect(model.compact?.progress == 0.68)
    }

    @Test @MainActor func optingOutOfTheClosedNotchStopsTheCommand() async throws {
        let preferences = Preferences(defaults: MemoryDefaults())
        preferences.values.pages = [Page(left: .script)]
        preferences.values.compactOrder = [.script]
        let model = ScriptModel(preferences: preferences, runner: Self.runner())
        defer { model.stop() }
        model.save(ScriptCommand(name: "Wait", command: "sleep 3600"))
        model.start()
        try await eventually("command started while closed") { model.isRunning }
        preferences.values.compactOrder = []
        try await eventually("command stopped after opting out") { !model.isRunning }
        #expect(model.compact == nil && model.output == nil)
    }
}
