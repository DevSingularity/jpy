import Foundation
import Testing
@testable import JPYKit

/// No test here measures anything: every answer is a copy of what macOS prints.
@MainActor @Suite struct SpeedTestTests {
    nonisolated static let answer = #"{"base_rtt": 21.8, "dl_throughput": 243000000, "end_date": "2026-12-31 02:43:05.877", "interface_name": "en0", "lud_self_h2_req_resp": [18.2, 21.9], "responsiveness": 508.4453125, "ul_throughput": 38400000}"#
    private static let offline = #"{"end_date": "2026-12-31 02:43:19.841", "error_code": -1004, "error_domain": "NSURLErrorDomain"}"#
    private let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Answers when the test says so.
    private actor Line {
        private var waiting: [CheckedContinuation<String?, Never>] = []
        var tests: Int { waiting.count }
        func measure() async -> String? { await withCheckedContinuation { waiting.append($0) } }
        func answer(_ text: String?) { waiting.removeFirst().resume(returning: text) }
    }

    @Test func readsWhatMacOSPrints() throws {
        let result = try #require(SpeedResult.parse(Self.answer, at: day))
        #expect(result.download == 243e6 && result.upload == 38.4e6 && result.date == day)
        #expect(Int(((result.response ?? 0) * 1000).rounded()) == 118 && result.pace == .fair)
        let unmeasured = try #require(SpeedResult.parse(#"{"dl_throughput": 1000, "ul_throughput": 1000}"#, at: day))
        #expect(unmeasured.response == nil && unmeasured.pace == nil)
    }

    @Test(arguments: ["", "nope", "[]", #"{"dl_throughput": 0, "ul_throughput": 5}"#, #"{"dl_throughput": -4, "ul_throughput": 5}"#, #"{"dl_throughput": 1e300, "ul_throughput": 5}"#,
                      #"{"dl_throughput": "fast", "ul_throughput": 5}"#, #"{"dl_throughput": 5}"#, #"{"dl_throughput": 5, "ul_throughput": 5, "error_code": -1009}"#])
    func aBrokenAnswerIsNoResult(_ text: String) {
        #expect(SpeedResult.parse(text, at: day) == nil && SpeedResult.parse(Self.offline, at: day) == nil)
    }

    @Test func saysHowLongAFileTakes() {
        let english = Locale(identifier: "en_US")
        func time(_ bits: Double) -> String { SpeedResult.fileTime(bits, locale: english) }
        #expect(time(243e6) == "1 GB in 33 sec" && time(8e6) == "1 GB in 17 min" && time(1e6) == "1 GB in 2 hr")
        #expect(time(1e14) == "1 GB in 1 sec" && time(100) == "1 GB takes days")
    }

    @Test func theResultStaysWithItsTime() async throws {
        let defaults = MemoryDefaults(), speed = SpeedTest(defaults: defaults) { Self.answer }
        #expect(speed.last == nil && !speed.isRunning)
        speed.start()
        #expect(speed.isRunning)
        try await eventually("measured") { !speed.isRunning }
        let later = SpeedTest(defaults: defaults) { nil }
        #expect(later.last == speed.last && later.last != nil)
        // Without a connection the old one is still there afterwards.
        later.start()
        try await eventually("failed") { later.hasFailed }
        #expect(later.last == speed.last)
        later.leave()
        #expect(!later.hasFailed)
    }

    @Test func stopEndsItAndALateAnswerIsNobodysResult() async throws {
        let line = Line(), speed = SpeedTest(defaults: nil) { await line.measure() }
        var ends = 0
        speed.ended = { _ in ends += 1 }
        speed.start()
        speed.start()
        while await line.tests == 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await line.tests == 1, "one at a time")
        speed.stop()
        #expect(!speed.isRunning)
        speed.start()
        while await line.tests < 2 { try await Task.sleep(for: .milliseconds(5)) }
        await line.answer(Self.offline)
        try await Task.sleep(for: .milliseconds(30))
        #expect(speed.isRunning && !speed.hasFailed && ends == 0)
        await line.answer(Self.answer)
        try await eventually("the second one") { speed.last != nil }
        #expect(!speed.isRunning && ends == 1)
    }

    @Test func itGoesOnWhileNobodyLooksAndIsThereAfterwards() {
        let speed = SpeedTest(defaults: nil) { try? await Task.sleep(for: .seconds(60)); return nil }
        speed.isShown = true
        speed.start()
        speed.leave()
        #expect(speed.isShown && speed.isRunning)
        speed.stop()
        speed.leave()
        #expect(!speed.isShown)
    }

    @Test func nothingMeasuresByItself() async throws {
        let line = Line(), model = SystemModel(speed: SpeedTest(defaults: nil) { await line.measure() })
        model.start()
        model.setVisible(true)
        model.speed.isShown = true
        try await Task.sleep(for: .milliseconds(50))
        model.setVisible(false)
        model.stop()
        #expect(await line.tests == 0)
        model.loadDemo()
        model.speed.start()
        #expect(!model.speed.isRunning)
        // Nothing anybody types or measures becomes part of it.
        #expect(SpeedTest.command == "/usr/bin/networkQuality -c 2>/dev/null")
    }
}
