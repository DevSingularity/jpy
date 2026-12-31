import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// Scripts written for xbar and SwiftBar.
@MainActor @Suite struct MenuLinesTests {
    private static func output(_ text: String, truncated: Bool = false) -> ScriptOutput { ScriptOutput(text: text, status: .exited(0), truncated: truncated) }
    private static func rows(_ text: String) throws -> [ScriptCard.Row] { try #require(output(text).card).rows }

    @Test func aScriptForAMenuBarIsRead() throws {
        let output = Self.output("""
            3 open | color=red sfimage=hammer.fill href=https://example.com/all
            Second title
            ---
            Fix the build | href="https://example.com/1?a=b" color='#0f0'
            Lint | passed | color=green
            ---
            Refresh now | refresh=true
            """)
        let card = try #require(output.card)
        #expect(output.isMenu && !card.needsYou && card.gauge == nil, "A count is no share.")
        #expect((card.value, card.symbol, card.link?.path(), card.dye) == ("3 open", "hammer.fill", "/all", Hue.red.hex))
        #expect(card.rows.map(\.label) == ["Second title", "Fix the build", "Lint", "Refresh now"])
        #expect(card.rows.map(\.value) == [nil, nil, "passed", nil])
        #expect(card.rows.map(\.startsGroup) == [false, true, false, true])
        #expect(card.rows.map(\.refreshes) == [false, false, false, true])
        #expect(card.rows[1].link?.absoluteString == "https://example.com/1?a=b" && card.rows[1].dye == 0x00FF00)
        #expect(card.text == "3 open\nSecond title\nFix the build | https://example.com/1?a=b\nLint | passed\nRefresh now")
        #expect(Self.output("68% used | color=red").card?.gauge == 0.68)
    }

    /// Everything here looked right before jpy knew the format.
    @Test(arguments: [
        "14:03", "Thu 31 Dec 14:03:11 CET 2026", "72% used\nFree | 149 GB\nPlain text", "ps aux | grep jpy", "a | b | c", "NAME | READY\nweb | 1/1", "| Name | Age |\n|---|---|\n| Sam | 31 |",
        "Shoes | size=42", "root | shell=/bin/zsh", "make | CC=clang", "Speed | 5 = fast", "Mode | terminal=tty1", "Rate | refresh=30", "Page | href=nowhere", "Font | font=Menlo", "Pixel | image=cat.png",
        "12:01 | level=info msg=\"color=red\"", "x | color=red and more", "---\ntitle: Notes\n---\nText", "a || b", "Total |", "--help | shows this", "x | y=1\n----------\nz",
    ])
    func otherOutputStaysAsItWas(_ text: String) {
        let output = Self.output(text)
        #expect(output.card == nil && !output.isMenu)
        #expect(output.shown == ScriptCard(value: output.hero, gauge: output.gauge, rows: output.details.map { .init(label: $0.label, value: $0.value) }))
    }

    /// Lines as they stand in the scripts people share.
    @Test(arguments: [
        "err | color=red", "⚡️ 12 ms|color=#ff0000", "● | color='green'", "● | color=", "Clock | trim=false size=12", "Refresh... | refresh=true", "Quit | bash='/a b/c' param1=quit terminal=false",
        "Open home folder | shell=open | param1=\"~/\"", "Open website | href=https://xbarapp.com | color=red | key=CmdOrCtrl+o", "Title\n---\nRow", "| sfimage=bolt", "Hot | color=red size=12\nCold",
    ])
    func whatIsMeantForAMenuCounts(_ text: String) throws {
        // Without its colour this line says nothing.
        guard text != "● | color=" else { return #expect(Self.output(text).card == nil) }
        let card = try #require(Self.output(text).card)
        #expect(!([card.value, card.text].compactMap { $0 } + card.rows.map(\.label)).contains { $0.contains("=") }, "Parameters are never text.")
    }

    @Test func unknownParametersAreDropped() throws {
        let rows = try Self.rows("T\n---\nA | whatever=1 md=true tooltip=\"a | b=c\" badge=9\nB | size=12\nC | key= href=https://example.com\nD | param1=a b href = https://example.com\nE | $")
        #expect(rows.map(\.label) == ["A", "B", "C", "D", "E"] && rows.map(\.value) == [nil, nil, nil, nil, "$"])
        #expect(rows.map { $0.link != nil } == [false, false, true, true, false])
        #expect(try Self.rows("T\n---\nShown\nBar | dropdown=false\nOption | alternate=true").map(\.label) == ["Shown"])
    }

    @Test func submenusAreFlatAndSpacesCanBeKept() throws {
        let rows = try Self.rows("T\n---\nTop\n--Inner | color=red\n-----\n----Deep\n  Trimmed | trim=true\n  Kept | trim=false\n---\n---\nLast\n---")
        #expect(rows.map(\.label) == ["Top", "Inner", "Deep", "Trimmed", "Kept", "Last"])
        #expect(rows.map(\.indent) == [0, 3, 6, 0, 2, 0])
        #expect(rows.map(\.startsGroup) == [true, false, true, false, false, true].enumerated().map { $0.offset > 0 && $0.element })
    }

    @Test func aShortenedRowStillSaysAllOfItself() throws {
        let rows = try Self.rows("Longest title | length=5\n---\nRelease notes | length=8\nShort | length=8\nOdd | length=-1")
        #expect(Self.output("Longest title | length=5\n---").card?.value == "Long…")
        #expect(rows.map(\.label) == ["Release…", "Short", "Odd"] && rows.map(\.full) == ["Release notes", nil, nil])
    }

    // MARK: What a click does

    @Test(arguments: ["bash=/bin/rm", "shell=open", "terminal=false", "bash='/a b' param1=x refresh=true", "SHELL=\"x\"", "param1=a b bash=x", "bash="])
    func aRowThatAsksForACommandIsOnlyText(_ parameters: String) throws {
        let row = try #require(try Self.rows("T\n---\nRow | href=https://example.com refresh=true \(parameters)").first)
        #expect(row.label == "Row" && row.runsCommand && !row.acts && row.link == nil && !row.refreshes)
        let title = try #require(Self.output("T | href=https://example.com refresh=true \(parameters)\n---").card)
        #expect(title.link == nil && !title.refreshes)
    }

    @Test(arguments: ["file:///etc/hosts", "javascript:alert(1)", "jpy://open/clocks", "mailto:a@example.com", "https://apple.com@example.com", "https://", "/etc/hosts", "https://example.com/\(String(repeating: "a", count: 2100))"])
    func onlyWebLinksOpen(_ address: String) throws {
        let row = try #require(try Self.rows("T\n---\nRow | href=\(address)").first)
        #expect(!row.acts && row.value == nil)
        #expect(try Self.rows("T\n---\nRow | href=http://example.com disabled=true").first?.acts == false)
        #expect(try Self.rows("T\n---\nRow | href=http://example.com").first?.link?.scheme == "http")
    }

    @Test func rowsActWithTheKeyboardAndForVoiceOver() throws {
        let card = try #require(Self.output("T\n---\nReport | href=https://example.com/r\nPlain\nRestart | bash=x\nLong name | length=5 refresh=true").card)
        var opened: [URL] = [], runs = 0
        let view = ScriptCardView(card: card, title: "Test", tint: .white, runAgain: { runs += 1 })
            .environment(\.openURL, OpenURLAction { opened.append($0); return .handled })
        let walk = KeyboardWalk(view, size: CGSize(width: 280, height: 160))
        defer { walk.close() }
        #expect(walk.items.filter { ["AXButton", "AXLink"].contains($0.role) }.map(\.label) == ["Report", "Long name"])
        #expect(walk.items.contains { $0.label == "Restart" && $0.value == "Does nothing here" })
        guard reachesButtons else { return }
        for _ in 0..<4 where walk.focus?.label != "Report" { walk.press(.tab) }
        #expect(walk.focus?.label == "Report")
        walk.press(.space)
        #expect(opened.map(\.absoluteString) == ["https://example.com/r"] && runs == 0)
        walk.press(.down)
        #expect(walk.focus?.label == "Long name", "The arrows skip rows that do nothing.")
        walk.press(.space)
        #expect(runs == 1 && opened.count == 1)
    }

    /// The row asks, the saved command answers.
    @Test func aRefreshRunsTheSavedCommandAndNothingElse() async throws {
        let marker = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        let preferences = Preferences(defaults: nil)
        let model = ScriptModel(preferences: preferences, runner: ScriptRunner(timeout: .seconds(3600), environment: ["ZDOTDIR": "/dev/null", "PATH": "/usr/bin:/bin"]))
        defer { model.stop() }
        let command = ScriptCommand(name: "Runs", command: "print x >> '\(marker.path)'; print \"$(wc -l < '\(marker.path)' | tr -d ' ') runs | color=red\\n---\\nAgain | refresh=true\"")
        model.save(command)
        model.setVisible(true)
        try await eventually("it ran") { model.output?.card?.value == "1 runs" && !model.isRunning }
        #expect(model.output?.card?.rows.first?.refreshes == true)
        model.runAgain(command)
        try await eventually("it ran again") { model.output?.card?.value == "2 runs" }
    }

    /// It never needs anybody, so on a page nobody sees it rests like plain text does.
    @Test func aMenuIsNotFollowedWhileClosed() async throws {
        let model = ScriptModel(preferences: Preferences(defaults: nil), runner: ScriptRunner(timeout: .seconds(3600), environment: ["ZDOTDIR": "/dev/null", "PATH": "/usr/bin:/bin"]))
        defer { model.stop() }
        let command = ScriptCommand(name: "Up", command: "print 'Up | color=green'")
        #expect(model.mayNeedYou(command))
        model.save(command)
        model.setVisible(true)
        try await eventually("it ran") { model.output?.isMenu == true }
        #expect(!model.mayNeedYou(command))
    }

    // MARK: Colours

    @Test func coloursAreReadAsPeopleWriteThem() {
        for (text, hex) in [("#f00", 0xFF0000), ("#F00A", 0xFF0000), ("#12ab9f", 0x12AB9F), ("#12AB9F80", 0x12AB9F), ("black,white", 0xFFFFFF), ("Red", Hue.red.hex)] as [(String, UInt32)] {
            #expect(MenuLines.dye(text) == hex, "\(text)")
        }
        for text in ["", "#", "#12", "#12345", "#ggg", "#１２３", "f00", "nocolour", ","] { #expect(MenuLines.dye(text) == nil, "\(text)") }
    }

    @Test(arguments: AppearanceOptions.Surface.allCases) func aColourIsReadableAndGivesWay(_ surface: AppearanceOptions.Surface) {
        var environment = EnvironmentValues()
        (environment.colorScheme, environment.surface, environment.component) = (.dark, surface, .script)
        for hex: UInt32 in [0x000000, 0x00008B, 0x8B0000, 0x0000FF, 0x1A7F37, 0xFFFFFF] {
            #expect(ScriptDye(hex: hex, otherwise: .white).resolve(in: environment).luminance >= surface.leastLuminance - 0.001)
        }
        let own = ActivityID.script.tint
        for source in [Palette.Source.none, .one(.hue(.green))] {
            environment.palette = Palette(source: source)
            #expect(ScriptDye(hex: 0xFF0000, otherwise: own).resolve(in: environment) == own.resolve(in: environment))
        }
    }

    // MARK: Hostile output

    @Test func anyMixOfPiecesIsReadOrLeftAlone() {
        var random = Seeded(state: 9)
        let pieces = ["|", "=", " ", "\n", "---", "\n---\n", "--", "\"", "'", "\\", "href=", "https://a.b", "file:///x", "bash=", "refresh=true", "color=red", "length=99999999999999999999", "length=1", "trim=false", "a", "👩‍👩‍👧", "\u{202E}", "\u{0}", "\t", "é"]
        for _ in 0..<1500 {
            let text = (0..<24).map { _ in pieces.randomElement(using: &random)! }.joined()
            guard let card = Self.output(text).card else { continue }
            for link in [card.link].compactMap({ $0 }) + card.rows.compactMap(\.link) { #expect(["http", "https"].contains(link.scheme)) }
            #expect(card.rows.allSatisfy { !($0.acts && $0.runsCommand) && !$0.label.isEmpty && !$0.label.contains("\u{202E}") })
        }
    }

    @Test(arguments: ["|", "| a=", "| ", "a=", "\"", "| a='", "--", "-\n", "---\n", "=\\", "x|refresh=true\n"])
    func longOutputIsReadAtOnce(_ piece: String) {
        let text = String(("T\n---\n" + String(repeating: piece, count: 16_000)).prefix(16_000)), clock = ContinuousClock()
        // A busy Mac runs this on its slow cores.
        #expect(clock.measure { _ = Self.output(text) } < .seconds(1.5))
    }

    @Test func aLineThatWasCutOffIsLeftOut() throws {
        #expect(Self.output("T\n---\nWhole | color=red\nCut | hre", truncated: true).card?.rows.map(\.label) == ["Whole"])
    }
}
