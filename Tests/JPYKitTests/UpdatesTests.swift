import Foundation
import Testing
@testable import JPYKit

@MainActor @Suite struct UpdatesTests {
    // MARK: Versions

    @Test func oddNotesAreReadQuickly() {
        let time = ContinuousClock().measure { _ = ReleaseFeed.plain(String(repeating: "<!-- [a](", count: 30_000)) }
        #expect(time < .seconds(5))
    }

    @Test(arguments: [("0.1.0", "0.2"), ("0.9.9", "0.10"), ("v1.0-beta.2", "1.0-beta.10"), ("1.0-beta", "1.0"), ("1.0", "1.0.1")])
    func ordersVersions(_ older: String, _ newer: String) throws {
        let (old, new) = (try #require(AppVersion(older)), try #require(AppVersion(newer)))
        #expect(old < new)
        #expect(!(new < old))
    }

    @Test func readsVersions() {
        #expect(AppVersion("v1.2") == AppVersion("1.2.0"))
        #expect(AppVersion("v1.2")?.description == "1.2")
        for odd in ["", "nightly", "1.2/../..", "1..2", "1.2 "] { #expect(AppVersion(odd) == nil) }
    }

    // MARK: Asking GitHub

    private func feed(_ status: Int, _ body: String = "", headers: [String: String] = [:]) -> ReleaseFeed {
        ReleaseFeed { (Data(body.utf8), HTTPURLResponse(url: $0.url!, statusCode: status, httpVersion: nil, headerFields: headers)!) }
    }

    private func failure(_ feed: ReleaseFeed) async -> UpdateFailure? {
        do throws(UpdateFailure) { _ = try await feed.newest(); return nil } catch { return error }
    }

    @Test func readsTheNewestRelease() async throws {
        let release = try await feed(200, ##"{"tag_name":"v0.2.0","html_url":"https://evil.example","body":"<!-- made -->\r\n## New\r\n* **Faster** [search](https://a.b)"}"##).newest()
        #expect(release.version == AppVersion("0.2.0"))
        #expect(release.notes == "New\n* Faster search")
        #expect(release.page.absoluteString == "https://github.com/DevSingularity/jpy/releases/tag/v0.2.0")
    }

    @Test func explainsWhatWentWrong() async {
        #expect(await failure(feed(404)) == .noRelease)
        #expect(await failure(feed(403, headers: ["X-RateLimit-Reset": "1800000000"])) == .rateLimited(until: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(await failure(feed(429)) == .rateLimited(until: nil))
        #expect(await failure(feed(500)) == .unreadable)
        #expect(await failure(feed(200, "<html>")) == .unreadable)
        #expect(await failure(feed(200, #"{"tag_name":"nightly"}"#)) == .unreadable)
        #expect(await failure(ReleaseFeed { _ in throw URLError(.notConnectedToInternet) }) == .offline)
    }

    @Test func saysNothingAboutThePerson() {
        let request = ReleaseFeed.request
        #expect(request.url?.absoluteString == "https://api.github.com/repos/DevSingularity/jpy/releases/latest")
        #expect(request.httpBody == nil)
        #expect(request.allHTTPHeaderFields == ["Accept": "application/vnd.github+json", "User-Agent": "ReleaseCheck/1.0", "Accept-Language": "en"])
    }

    // MARK: Once a week

    private func withDefaults(_ body: (UserDefaults) async throws -> Void) async rethrows {
        let name = "jpy-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try await body(defaults)
    }

    @Test func remembersWhatItFound() async throws {
        try await withDefaults { defaults in
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            var now = start
            let model = UpdateModel(feed: feed(200, #"{"tag_name":"v0.2.0"}"#), current: AppVersion("0.1.0"), defaults: defaults, now: { now })
            #expect(model.nextWait == 0)
            await model.check()
            #expect(model.available?.tag == "v0.2.0")
            now = start.addingTimeInterval(UpdateModel.day)
            #expect(model.nextWait == UpdateModel.week - UpdateModel.day)
            now = start.addingTimeInterval(-10 * UpdateModel.week)
            #expect(model.nextWait == UpdateModel.week)
            #expect(UpdateModel(feed: feed(404), current: AppVersion("0.1.0"), defaults: defaults).available != nil)
            #expect(UpdateModel(feed: feed(404), current: AppVersion("0.2.0"), defaults: defaults).available == nil)
        }
    }

    @Test func aFailedCheckKeepsWhatWasKnownAndWaitsADay() async throws {
        try await withDefaults { defaults in
            await UpdateModel(feed: feed(200, #"{"tag_name":"v0.2.0"}"#), current: AppVersion("0.1.0"), defaults: defaults).check()
            let model = UpdateModel(feed: feed(404), current: AppVersion("0.1.0"), defaults: defaults)
            await model.check()
            #expect(model.failure == .noRelease)
            #expect(model.available != nil)
            #expect(model.nextWait == UpdateModel.day)
        }
    }

    @Test func looksByItselfOnlyWhenTurnedOn() async throws {
        try await withDefaults { defaults in
            #expect(!PreferenceValues().checksForUpdates)
            let calls = Counter()
            let model = UpdateModel(feed: ReleaseFeed { _ in await calls.add(); throw URLError(.timedOut) }, current: nil, defaults: defaults)
            let preferences = Preferences(defaults: nil)
            model.followChoice(in: preferences)
            for _ in 0..<50 { await Task.yield() }
            #expect(await calls.count == 0)
            preferences.values.checksForUpdates = true
            try await eventually("asked") { model.failure == .offline }
            for _ in 0..<50 { await Task.yield() }
            #expect(await calls.count == 1)
            preferences.values.checksForUpdates = false
        }
    }

    @Test func twoChecksAtOnceAskOnce() async {
        let calls = Counter()
        let model = UpdateModel(feed: ReleaseFeed { _ in await calls.add(); throw URLError(.timedOut) }, current: nil, defaults: nil)
        async let one: Void = model.check()
        async let two: Void = model.check()
        _ = await (one, two)
        #expect(await calls.count == 1)
        #expect(!model.isChecking)
    }
}

private actor Counter {
    private(set) var count = 0
    func add() { count += 1 }
}
