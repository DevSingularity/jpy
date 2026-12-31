import AppKit
import Testing
@testable import JPYKit

@Suite struct CaptureLayoutTests {
    /// Ten pixels a character, 20 high, 30 from line to line.
    private func line(_ text: String, x: CGFloat = 0, row: CGFloat) -> TextFragment {
        TextFragment(text: text, frame: CGRect(x: x, y: row * 30, width: CGFloat(text.count) * 10, height: 20))
    }

    private func arrange(_ fragments: [TextFragment], joins: Bool = false) -> String { TextLayout.arrange(fragments.shuffled(), joinsLines: joins).text }

    @Test func keepsLineBreaksAndParagraphs() {
        #expect(arrange([line("First", row: 0), line("second", row: 1), line("third", row: 2), line("New part", row: 4)]) == "First\nsecond\nthird\n\nNew part")
        #expect(arrange([]) == "")
    }

    @Test func readsColumnsOneAfterTheOther() {
        let left = ["The harbour opens at six", "and closes when the last", "ferry has come back in."], right = ["Tickets are sold on board", "by the crew, who also", "help with bicycles there."]
        let fragments = [line("A title that runs across both of the columns", row: 0)]
            + left.enumerated().map { line($1, row: CGFloat($0) + 1) } + right.enumerated().map { line($1, x: 300, row: CGFloat($0) + 1) }
        #expect(arrange(fragments) == "A title that runs across both of the columns\n\n" + left.joined(separator: "\n") + "\n\n" + right.joined(separator: "\n"))
    }

    @Test func keepsTableRowsTogether() {
        let fragments = [line("Name", row: 0), line("Price", x: 200, row: 0), line("Tea", row: 1), line("2.50", x: 200, row: 1),
                         line("Coffee", row: 2), line("3.00", x: 200, row: 2), line("Cake", row: 3), line("4.20", x: 200, row: 3)]
        #expect(arrange(fragments) == "Name\tPrice\nTea\t2.50\nCoffee\t3.00\nCake\t4.20")
    }

    @Test func keepsIndentationOfCode() {
        let fragments = [line("func greet() {", row: 0), line("if isLate {", x: 40, row: 1), line("return // go", x: 80, row: 2), line("}", x: 40, row: 3), line("}", row: 4)]
        #expect(arrange(fragments, joins: true) == "func greet() {\n    if isLate {\n        return // go\n    }\n}")
    }

    @Test func aStruckZeroIsAZeroInCode() {
        let fragments = [line("let a = Ø;", row: 0), line("let b = 1Ø0;", row: 1), line("let ø_navn = 2;", row: 2)]
        #expect(arrange(fragments) == "let a = 0;\nlet b = 100;\nlet ø_navn = 2;")
        #expect(arrange([line("Ø is an island", row: 0)]) == "Ø is an island")
    }

    @Test func proseLosesItsIndentation() {
        #expect(arrange([line("A centred heading", x: 60, row: 0), line("with a longer line below it", row: 1)]) == "A centred heading\nwith a longer line below it")
    }

    /// A large display full of small text.
    @Test func aFullScreenTakesNoTime() {
        let page = (0..<180).flatMap { row in (0..<5).map { line("word \(row) and \($0) more", x: CGFloat($0) * 230 + CGFloat(row % 7), row: CGFloat(row)) } }
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        #expect(!arrange(page).isEmpty)
        let seconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
        #expect(seconds < 2, "\(seconds)")
    }

    @Test func joinsOnlyLinesThatWereWrapped() {
        let fragments = [line("The ferry leaves at noon and", row: 0), line("returns before the exhi-", row: 1), line("bition closes.", row: 2), line("Bring:", row: 3),
                         line("- a coat that is really warm", row: 4), line("- water", row: 5)]
        #expect(arrange(fragments, joins: true) == "The ferry leaves at noon and returns before the exhibition closes.\nBring:\n- a coat that is really warm\n- water")
        #expect(arrange(fragments).split(separator: "\n").count == 6)
    }
}

/// Real recognition on drawn pictures.
@Suite struct CaptureReaderTests {
    private func read(_ file: URL, _ mode: CaptureReader.Mode = .text, joins: Bool = false) async -> CaptureReading? {
        defer { try? FileManager.default.removeItem(at: file) }
        guard case .found(let reading) = await CaptureReader.read(file, as: mode, joinsLines: joins, helper: nil) else { return nil }
        return reading
    }

    @Test func readsLines() async throws {
        let file = try CapturePictures.text([.init(text: "Meeting moved to Friday", x: 30, y: 30), .init(text: "Bring the signed contract", x: 30, y: 80)], size: CGSize(width: 600, height: 160))
        #expect(await read(file) == CaptureReading(kind: .text, "Meeting moved to Friday\nBring the signed contract"))
    }

    @Test func readsIndentedCode() async throws {
        let font = NSFont.monospacedSystemFont(ofSize: 28, weight: .regular)
        let step = ("0" as NSString).size(withAttributes: [.font: font]).width
        let source = ["func total(items: [Int]) -> Int {", "    var sum = 0", "    for item in items {", "        sum += item", "    }", "    return sum", "}"]
        let lines = source.enumerated().map { index, text in
            CapturePictures.Line(text: text.trimmingCharacters(in: .whitespaces), x: 30 + CGFloat(text.prefix { $0 == " " }.count) * step, y: 30 + CGFloat(index) * 42)
        }
        let text = await read(try CapturePictures.text(lines, size: CGSize(width: 800, height: 360), font: font))?.text
        #expect(text == source.joined(separator: "\n"))
    }

    @Test func readsColumns() async throws {
        let left = ["The harbour opens at six", "and closes when the last", "ferry has come back in."], right = ["Tickets are sold on board", "by the crew, who will also", "help with your bicycles."]
        let lines = left.enumerated().map { CapturePictures.Line(text: $1, x: 30, y: 30 + CGFloat($0) * 42) } + right.enumerated().map { CapturePictures.Line(text: $1, x: 520, y: 30 + CGFloat($0) * 42) }
        #expect(await read(try CapturePictures.text(lines, size: CGSize(width: 940, height: 190)))?.text == left.joined(separator: "\n") + "\n\n" + right.joined(separator: "\n"))
    }

    @Test func readsCodes() async throws {
        let link = "https://example.com/menu?table=12"
        #expect(await read(try CapturePictures.code(link), .code) == CaptureReading(kind: .code, link))
        #expect(await read(try CapturePictures.code(link)) == CaptureReading(kind: .code, link))
        #expect(await read(try CapturePictures.blank(), .code) == nil)
        #expect(await read(try CapturePictures.blank()) == nil)
    }

    @Test func offersOnlyWebLinks() {
        #expect(CaptureReading(kind: .code, "https://example.com")?.link != nil)
        for text in ["WIFI:S:Cafe;P:secret;;", "file:///etc/passwd", "javascript:alert(1)", "https://a.com\nhttps://b.com"] {
            #expect(CaptureReading(kind: .code, text)?.link == nil && CaptureReading(kind: .code, text) != nil)
        }
        #expect(CaptureReading(kind: .text, "https://example.com")?.link == nil)
    }

    /// Anybody can print a code.
    @Test func aCodeCannotHideWhatItSays() throws {
        let odd = try #require(CaptureReading(kind: .code, "pay\u{0}\u{1B}[2K\u{202E}moc.knab\u{200B}\r\nnow"))
        #expect(odd.text == "pay[2Kmoc.knab\nnow")
        // Cyrillic letters that look like Latin ones.
        let link = try #require(CaptureReading(kind: .code, "https://\u{430}\u{440}\u{440}le.com/login"))
        #expect(link.text.hasPrefix("https://xn--") && link.link?.absoluteString == link.text)
        #expect(CaptureReading(kind: .code, " \u{200B}\n") == nil)
        #expect(CaptureReading(kind: .code, String(repeating: "a", count: 200_000))?.text.count == CaptureReading.longest)
    }

    @Test func aSecondProcessReadsAndEnds() async throws {
        let folder = URL.temporaryDirectory.appending(path: "jpy-capture-reader-\(UUID().uuidString)"), helper = folder.appending(path: "helper")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func answer(_ script: String) async throws -> CaptureReader.Answer {
            try Data("#!/bin/sh\n\(script)\n".utf8).write(to: helper)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
            return await CaptureReader.read(URL(filePath: "/a b.png"), as: .text, joinsLines: true, helper: helper)
        }
        let found = CaptureReader.Answer.found(try #require(CaptureReading(kind: .text, "Hello")))
        let printed = try JSONEncoder().encode(found).base64EncodedString()
        #expect(try await answer("[ \"$*\" = '--read-capture text joined /a b.png' ] && echo \(printed) | base64 -D") == found)
        #expect(try await answer("exit 1") == .failed)
        #expect(try await answer("echo nonsense") == .failed)
        #expect(await CaptureReader.read(URL(filePath: "/a.png"), as: .text, joinsLines: true, helper: folder.appending(path: "gone")) == .failed)
        #expect(await CaptureReader.read(URL(filePath: "/nowhere.png"), as: .text, joinsLines: true, helper: nil) == .failed)
    }
}
