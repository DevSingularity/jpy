import Foundation
import Testing
@testable import JPYKit

@Suite struct ScriptCardTests {
    private static func card(_ fields: String) -> ScriptCard? { ScriptCard("{\"card\":1,\(fields)}") }

    @Test func aCommandCanPrintACard() throws {
        let output = ScriptOutput(text: """
            {
              "card": 1, "closed": "3 red", "symbol": "hammer.fill", "title": "Nightly", "value": "3 failed", "gauge": 0.4,
              "chart": [1, 2.5, 0], "attention": true, "link": "https://example.com/nightly",
              "rows": [{"label": "Tests", "value": 412}, {"label": "Report", "link": "https://example.com/report"}]
            }
            """, status: .exited(0))
        let card = try #require(output.card)
        #expect((card.closed, card.symbol, card.title, card.value) == ("3 red", "hammer.fill", "Nightly", "3 failed"))
        #expect(card.gauge == 0.4 && card.chart == [1, 2.5, 0] && card.needsYou)
        #expect(card.link?.absoluteString == "https://example.com/nightly")
        #expect(card.rows.map(\.value) == ["412", nil] && card.rows[1].link?.host() == "example.com")
        #expect(output.shown == card && output.anyLink == card.rows[1].link)
        #expect(card.text == "Nightly\n3 failed\nTests | 412\nReport | https://example.com/report")
    }

    @Test(arguments: [
        #""closed": 5.5e400, "value": "ok""#, #""symbol": "no.such.symbol", "value": "ok""#, #""title": ["x"], "value": "ok""#, #""gauge": 64, "value": "ok""#, #""gauge": true, "value": "ok""#,
        #""rows": "none", "value": "ok""#, #""rows": [1, {"value": "x"}, {"label": ""}], "value": "ok""#, #""chart": [1], "value": "ok""#, #""chart": ["a", null, 1e300], "value": "ok""#,
        #""attention": 1, "value": "ok""#, #""attention": "yes", "value": "ok""#, #""link": "http://example.com", "value": "ok""#, #""link": "https://apple.com@example.com/", "value": "ok""#,
        #""link": "file:///etc/hosts", "value": "ok""#, #""link": "https://", "value": "ok""#, #""command": "rm -rf /", "value": "ok""#,
    ])
    func aWrongFieldOnlyLosesItself(_ fields: String) {
        // A number no computer knows makes the whole text no JSON.
        guard !fields.contains("e400") else { return #expect(Self.card(fields) == nil || Self.card(fields)?.value == "ok") }
        #expect(Self.card(fields) == ScriptCard(value: "ok"))
    }

    @Test(arguments: ["{}", "[1]", #"{"card":2,"value":"x"}"#, #"{"card":true,"value":"x"}"#, #"{"card":"1"}"#, #"{"card":1,"value":"x"} and more"#, #"{"value":"x"}"#, "68% used"])
    func anythingElseIsShownAsItIs(_ text: String) {
        let output = ScriptOutput(text: text, status: .exited(0))
        #expect(output.card == nil && output.hero == text && output.shown.value == text)
    }

    @Test func textIsOneShortReadableLine() throws {
        let long = String(repeating: "a", count: 5000), hidden = #"a\u0007\u202Eb\n c\u200B"#
        let card = try #require(Self.card(#""title":"\#(hidden)","value":"\#(long)","closed":"⚠️ 👩‍👩‍👧","rows":[\#(Array(repeating: #"{"label":"x"}"#, count: 80).joined(separator: ","))]"#))
        #expect(card.title == "a b c")
        #expect(card.value?.count == 80)
        #expect(card.closed == "⚠️ 👩‍👩‍👧")
        #expect(card.rows.count == 50)
        #expect(ScriptCard("{\"card\":1,\"value\":\"\(String(repeating: "a", count: 20_000))\"}") == nil)
    }

    @Test func anyMixOfPiecesIsReadOrLeftAlone() {
        var random = Seeded(state: 5)
        let values = ["1", "-1", "1e308", "true", "null", "\"x\"", "\"\\u0000\"", "\"https://a.b\"", "\"javascript:alert(1)\"", "[]", "[1,2,3]", "[[1]]", "{}", "[{\"label\":\"a\",\"link\":\"file:///x\"}]", "\"\u{301}\u{301}\""]
        for _ in 0..<400 {
            let fields = ["closed", "symbol", "title", "value", "gauge", "rows", "chart", "attention", "link", "progress", "ends", "done", "failed"]
                .map { "\"\($0)\":\(values.randomElement(using: &random)!)" }.joined(separator: ",")
            guard let card = Self.card(fields) else { Issue.record("Not read: \(fields)"); continue }
            for link in [card.link].compactMap({ $0 }) + card.rows.compactMap(\.link) { #expect(link.scheme == "https") }
            #expect(card.gauge.map { (0...1).contains($0) } ?? true)
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let entry = ProgramProgress(id: "x.json", data: Data("{\"card\":1,\(fields)}".utf8), created: now, saved: now)
            #expect(entry.map { $0.ends <= now.addingTimeInterval(ProgramProgress.longestLife) } == true)
        }
    }

    /// Every example has to run on a Mac as it comes, and print what jpy can draw.
    @Test func theExamplesPrintCards() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "we\"ird \(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = ScriptRunner(timeout: .seconds(3600), environment: ["HOME": folder.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"])
        _ = await runner.run("cd \"$HOME\"; git init -q -b 'a\"b'; touch 'one\"\\two' ümlaut")
        for example in ScriptCommand.examples {
            let output = try #require(await runner.run(example.command))
            // A Mac without a battery says so in plain text.
            guard output.text != "No battery" else { continue }
            #expect(output.status == .exited(0) && output.card?.value != nil && output.card?.rows.isEmpty == false, "\(example.name): \(output.text)")
            #expect(example.name == "Git status" || output.card?.gauge != nil, "\(example.name): \(output.text)")
        }
    }
}
