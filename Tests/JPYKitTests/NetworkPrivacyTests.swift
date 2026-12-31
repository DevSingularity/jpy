import Foundation
import Testing
@testable import JPYKit

/// README names every address jpy contacts and what each one learns.
@Suite struct NetworkPrivacyTests {
    /// Where a session goes when `from` answers that the page is at `to`.
    private func redirect(_ session: URLSession, from: String, to: String) async throws -> URL? {
        let start = try #require(URL(string: from)), target = try #require(URL(string: to))
        let answer = try #require(HTTPURLResponse(url: start, statusCode: 301, httpVersion: nil, headerFields: ["Location": to]))
        guard let delegate = session.delegate as? any URLSessionTaskDelegate else { return target }
        let task = session.dataTask(with: start)
        return await withCheckedContinuation { (done: CheckedContinuation<URL?, Never>) in
            let reply: @Sendable (URLRequest?) -> Void = { done.resume(returning: $0?.url) }
            if delegate.urlSession?(session, task: task, willPerformHTTPRedirection: answer, newRequest: URLRequest(url: target), completionHandler: reply) == nil { done.resume(returning: target) }
        }
    }

    @Test func noAnswerSendsAQuestionToAnotherHost() async throws {
        let weather = "https://api.open-meteo.com/v1/forecast?latitude=59.9", github = "https://api.github.com/repos/a/b/releases/latest"
        #expect(try await redirect(OpenMeteo.session, from: weather, to: "https://example.com/?latitude=59.9") == nil)
        #expect(try await redirect(ReleaseFeed.session, from: github, to: "https://example.com/") == nil)
        #expect(try await redirect(ReleaseFeed.session, from: github, to: "http://api.github.com/repositories/1") == nil)
        // A project with a new name keeps its updates.
        #expect(try await redirect(ReleaseFeed.session, from: github, to: "https://api.github.com/repositories/1") != nil)
    }

    /// A new service is a new address, and the README has to say so.
    @Test func theReadmeNamesTheAddressOfEveryTaskService() async throws {
        let readme = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../README.md"), encoding: .utf8)
        let services = ConnectorID.allCases.filter { $0.tasks != nil }
        #expect(services.map(\.title) == ["Todoist", "TickTick", "Linear"])
        for service in services {
            let asked = AskedHosts(), connect = try #require(service.tasks)
            _ = try? await connect("secret", asked).today(TaskQuery(now: Date(), calendar: .current, includesDone: true, includesAhead: true))
            let hosts = await asked.hosts
            #expect(hosts.count == 1, "\(service.title) asks \(hosts)")
            for host in hosts { #expect(readme.contains("| `\(host)` | You connected \(service.title) |")) }
        }
    }

    /// It is a tool of macOS, so its address is in none of jpy's own files.
    @Test func theReadmeSaysThatTheSpeedTestAsksApple() throws {
        let readme = try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../README.md"), encoding: .utf8)
        #expect(readme.contains("| `mensura.cdn-apple.com` | You press **Start** or **Test again** in System's speed test"))
        #expect(SpeedTest.notice.contains("uses data") && SpeedTest.notice.contains("a server of Apple"))
    }

    @Test func weatherDoesNotTellThePersonsLanguages() {
        #expect(OpenMeteo.session.configuration.httpAdditionalHeaders?["Accept-Language"] as? String == "en")
    }

    /// Everybody who types a currency asks for the same table, so nobody learns which one or how much.
    @Test func ratesAreAskedForWithoutWhatWasTyped() async throws {
        let request = ExchangeRates.request
        #expect(request.url?.absoluteString == "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml" && request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "RateTable/1.0" && request.value(forHTTPHeaderField: "Accept-Language") == "en")
        #expect(try await redirect(ExchangeRates.session, from: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml", to: "https://example.com/") == nil)
    }

    @Test func anAnswerWithoutAnEndIsNotKept() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LongAnswer.self]
        let session = URLSession(configuration: configuration), request = URLRequest(url: try #require(URL(string: "https://example.com")))
        #expect(try await session.answer(to: request, limit: LongAnswer.size).0.count == LongAnswer.size)
        await #expect(throws: URLError.self) { try await session.answer(to: request, limit: LongAnswer.size - 1) }
    }
}

private actor AskedHosts: TaskTransport {
    private(set) var hosts: Set<String> = []

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if let host = request.url?.host() { hosts.insert(host) }
        throw URLError(.notConnectedToInternet)
    }
}

private final class LongAnswer: URLProtocol {
    static let size = 100_000

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for _ in 0..<10 { client?.urlProtocol(self, didLoad: Data(count: Self.size / 10)) }
        client?.urlProtocolDidFinishLoading(self)
    }
}
