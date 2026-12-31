import Foundation
import SwiftUI
import Testing
@testable import JPYKit

/// Every program here is a stand-in in a temporary folder. The real one holds somebody's login, so no test may run it.
@Suite struct GitHubCLITests {
    /// Notes how it was called, then does what the test says.
    private final class StandIn {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-gh-\(UUID().uuidString)", directoryHint: .isDirectory)
        var program: URL { folder.appending(path: "gh") }
        /// Patient, because a busy Mac can take long to get here.
        var cli: GitHubCLI { GitHubCLI(places: [folder.appending(path: "not-there"), program], timeout: 600) }

        init(_ script: String) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try answer(script)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        func answer(_ script: String) throws {
            let log = "echo \"$* telemetry=$GH_TELEMETRY\" >> '\(folder.path)/calls'\n"
            try Data("#!/bin/sh\n\(log)\(script)\n".utf8).write(to: program)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        }

        var calls: [String] { ((try? String(contentsOf: folder.appending(path: "calls"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    }

    private func failure(_ script: String, timeout: TimeInterval = 600) async throws -> GitHubCLI.Failure? {
        let standIn = try StandIn(script)
        var cli = standIn.cli
        cli.timeout = timeout
        do { _ = try await cli.token() } catch { return try #require(error as? GitHubCLI.Failure) }
        return nil
    }

    @Test func asksOnlyForTheLoginOfGitHubItself() async throws {
        let standIn = try StandIn("echo 'This token will expire' >&2; echo gho_fixture")
        #expect(standIn.cli.isInstalled)
        #expect(try await standIn.cli.token() == "gho_fixture")
        // Never a refresh, which could lose the login when it is stopped, and never the login of a company's own server.
        #expect(standIn.calls == ["auth token --hostname github.com --no-refresh telemetry=false"])
    }

    @Test func everyWayItCanFailHasItsOwnSentence() async throws {
        #expect(try await failure("echo 'no oauth token found for github.com' >&2; exit 1") == .noLogin)
        #expect(try await failure("echo 'unknown flag: --no-refresh' >&2; exit 1") == .tooOld)
        #expect(try await failure("exec sleep 30", timeout: 0.2) == .noAnswer)
        #expect(try await failure("") == .noAnswer)
        #expect(try await failure("printf 'one\\ntwo'") == .noAnswer)
        #expect(try await failure("printf 'tok\\033en'") == .noAnswer)
        #expect(try await failure("exec head -c 60000 /dev/zero") == .noAnswer)
        let missing = GitHubCLI(places: [FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)])
        #expect(!missing.isInstalled)
        await #expect(throws: GitHubCLI.Failure.notInstalled) { try await missing.token() }
    }

    @Test func whatItPrintsNeverReachesAnErrorText() async throws {
        let standIn = try StandIn("echo gho_fixture; echo gho_fixture >&2; exit 1")
        await #expect { try await standIn.cli.token() } throws: { !"\($0) \($0.localizedDescription) \((($0 as? GitHubCLI.Failure)?.text) ?? "")".contains("fixture") }
    }

    @MainActor @Test func theLoginIsInMemoryOnlyAndAskedForAgainAfterAStart() async throws {
        let standIn = try StandIn("echo gho_fixture"), store = MemorySecretStore(), defaults = MemoryDefaults()
        let first = Connections(store: store, defaults: defaults, cli: standIn.cli)
        #expect(first.offersGitHubCLI && standIn.calls.isEmpty)
        try await first.connectGitHubCLI()
        #expect(first.connected == [.github] && first.usesGitHubCLI)
        #expect(try await first.githubToken() == "gho_fixture")
        #expect(standIn.calls.count == 1)
        #expect(store.secret(for: .github) == nil && !"\(defaults.stored)".contains("fixture"))

        // The next start remembers the choice, and asks only when somebody needs it.
        let second = Connections(store: store, defaults: defaults, cli: standIn.cli)
        #expect(second.connected == [.github] && second.usesGitHubCLI && second.token(for: .github) == nil && standIn.calls.count == 1)
        #expect(try await second.githubToken() == "gho_fixture")
        #expect(standIn.calls.count == 2)

        try second.disconnect(.github)
        #expect(second.connected.isEmpty && !second.usesGitHubCLI)
        #expect(try await second.githubToken() == nil)
        #expect(!Connections(store: store, defaults: defaults, cli: standIn.cli).usesGitHubCLI && standIn.calls.count == 2)
    }

    @MainActor @Test func aFailureConnectsNothingAndATokenTakesOver() async throws {
        let standIn = try StandIn("exit 1"), store = MemorySecretStore()
        let connections = Connections(store: store, defaults: nil, cli: standIn.cli)
        await #expect(throws: GitHubCLI.Failure.noLogin) { try await connections.connectGitHubCLI() }
        #expect(connections.connected.isEmpty && connections.revision == 0)
        try standIn.answer("echo gho_fixture")
        try await connections.connectGitHubCLI()
        try connections.connect(.github, token: "pasted")
        #expect(!connections.usesGitHubCLI && connections.token(for: .github) == "pasted" && store.secret(for: .github) == "pasted")
    }

    @MainActor @Test func aLoginThatComesAfterDisconnectingIsDropped() async throws {
        let standIn = try StandIn("echo gho_fixture"), defaults = MemoryDefaults()
        defaults.stored = ["connected": ["github"], "usesGitHubCLI": true]
        let connections = Connections(store: MemorySecretStore(), defaults: defaults, cli: standIn.cli)
        try standIn.answer("while [ ! -e '\(standIn.folder.path)/go' ]; do sleep 0.02; done; echo gho_fixture")
        let asking = Task { try await connections.githubToken() }
        try await eventually("asked") { standIn.calls.count == 1 }
        try connections.disconnect(.github)
        try Data().write(to: standIn.folder.appending(path: "go"))
        await #expect(throws: CancellationError.self) { try await asking.value }
        #expect(connections.token(for: .github) == nil)
    }

    /// Settings shows GitHub in two places. What somebody pasted in one last must win, and has to go when they disconnect.
    @MainActor @Test func aTokenPastedWhileItIsAskedWins() async throws {
        let standIn = try StandIn(""), store = MemorySecretStore()
        try standIn.answer("while [ ! -e '\(standIn.folder.path)/go' ]; do sleep 0.02; done; echo gho_fixture")
        let connections = Connections(store: store, defaults: nil, cli: standIn.cli)
        let asking = Task { try await connections.connectGitHubCLI() }
        try await eventually("asked") { standIn.calls.count == 1 }
        try connections.connect(.github, token: "pasted")
        try Data().write(to: standIn.folder.appending(path: "go"))
        _ = await asking.result
        #expect(!connections.usesGitHubCLI && connections.token(for: .github) == "pasted")
        try connections.disconnect(.github)
        #expect(store.secret(for: .github) == nil)
    }

    @MainActor @Test func cancelWhileItIsAskedConnectsNothing() async throws {
        let standIn = try StandIn("")
        try standIn.answer("while [ ! -e '\(standIn.folder.path)/go' ]; do sleep 0.02; done; echo gho_fixture")
        let connections = Connections(store: MemorySecretStore(), defaults: nil, cli: standIn.cli)
        let asking = Task { try await connections.connectGitHubCLI() }
        try await eventually("asked") { standIn.calls.count == 1 }
        asking.cancel()
        try Data().write(to: standIn.folder.appending(path: "go"))
        _ = await asking.result
        #expect(connections.connected.isEmpty && !connections.usesGitHubCLI)
    }

    /// Right after a login the Mac can be too busy to answer. That passes by itself, so Settings asks for nothing and jpy tries again.
    @Test func aToolThatGivesNoAnswerIsNotALoginThatIsOver() {
        #expect(!PullFailure.cli(.noAnswer).needsLogin)
        #expect([GitHubCLI.Failure.noLogin, .notInstalled, .tooOld].allSatisfy { PullFailure.cli($0).needsLogin })
    }

    /// GitHub ends some logins after a few hours. The tool renews its own when somebody uses it, so a new one is asked for once.
    @MainActor @Test func aLoginThatIsOverIsAskedForOnceMore() async throws {
        let standIn = try StandIn("echo gho_old"), defaults = MemoryDefaults()
        defaults.stored = ["connected": ["github"], "usesGitHubCLI": true]
        let connections = Connections(store: MemorySecretStore(), defaults: defaults, cli: standIn.cli)
        #expect(try await connections.githubToken() == "gho_old")
        try standIn.answer("echo gho_new")
        let transport = LoginFixture(accepts: "gho_new")
        let model = PullsModel(connections: connections, preferences: Preferences(defaults: nil), transport: transport)
        defer { model.stop() }
        model.setVisible(true)
        try await eventually("read with the new login") { model.status == .ready }
        #expect(await transport.seen == ["Bearer gho_old", "Bearer gho_new"])
    }

    @MainActor @Test func theTileSaysWhatHappenedAndTriesAgain() async throws {
        let standIn = try StandIn("exit 1"), defaults = MemoryDefaults()
        defaults.stored = ["connected": ["github"], "usesGitHubCLI": true]
        let connections = Connections(store: MemorySecretStore(), defaults: defaults, cli: standIn.cli)
        let transport = LoginFixture(accepts: "gho_fixture")
        let model = PullsModel(connections: connections, preferences: Preferences(defaults: nil), transport: transport)
        defer { model.stop() }
        model.setVisible(true)
        try await eventually("no login") { model.status == .failed(.cli(.noLogin)) }
        #expect(await transport.seen.isEmpty)
        func tile() -> [AXItem] {
            AccessibilityTree.read(PullsView(model: model, state: NotchState(), size: .half), size: CGSize(width: Theme.halfWidth, height: Theme.contentHeight))
        }
        #expect(tile().contains { $0.label == "Try again" })

        // Over for good: the tool hands out the same one again.
        try standIn.answer("echo gho_over")
        model.retry()
        try await eventually("refused") { model.status == .failed(.badToken) }
        #expect(tile().contains { ($0.label + $0.value).contains("gh auth login") })

        try standIn.answer("echo gho_fixture")
        model.retry()
        try await eventually("works again") { model.status == .ready }
    }

    @MainActor @Test func theButtonIsThereOnlyWithTheToolAndSaysWhatTheLoginCanDo() throws {
        func row(_ cli: GitHubCLI?, _ service: ConnectorID = .github) -> [AXItem] {
            let connections = Connections(store: MemorySecretStore(), defaults: nil, cli: cli)
            return AccessibilityTree.read(ConnectorRow(connector: service, connections: connections, isEditing: true), size: CGSize(width: 480, height: 400))
        }
        let standIn = try StandIn("echo gho_fixture")
        let shown = row(standIn.cli)
        #expect(shown.contains { $0.label == "Use my GitHub CLI login" })
        #expect(shown.contains { ($0.label + $0.value).contains("can also change your repositories") })
        #expect(!row(nil).contains { $0.label == "Use my GitHub CLI login" } && !row(standIn.cli, .todoist).contains { $0.label == "Use my GitHub CLI login" })
        #expect(standIn.calls.isEmpty)
    }
}

/// GitHub, which takes one login and refuses the rest.
private actor LoginFixture: TaskTransport {
    private let accepts: String
    private(set) var seen: [String] = []

    init(accepts: String) { self.accepts = accepts }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let login = request.value(forHTTPHeaderField: "Authorization") ?? ""
        seen.append(login)
        let queue = #"{"issueCount":0,"pageInfo":{"hasNextPage":false},"nodes":[]}"#
        let body = #"{"data":{"viewer":{"login":"developer"},"reviews":\#(queue),"mine":\#(queue)}}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: login == "Bearer \(accepts)" ? 200 : 401, httpVersion: nil, headerFields: nil)!)
    }
}
