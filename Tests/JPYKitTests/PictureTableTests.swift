import AppKit
import Testing
@testable import JPYKit

@Suite struct PictureTableTests {
    private func table(_ rows: [[String]]) throws -> PictureTable { try #require(PictureTable(rows)) }

    @Test func tabsAndHTMLSayTheSame() throws {
        let made = try table([["City", "People"], ["Oslo", "717,000"]])
        #expect(made.text == "City\tPeople\nOslo\t717,000")
        #expect(made.html == "<meta charset=\"utf-8\"><table><tr><td>City</td><td>People</td></tr><tr><td>Oslo</td><td>717,000</td></tr></table>")
    }

    @Test func wordsFromAPictureCannotActAsHTML() throws {
        let made = try table([["<script>x</script>", "\"><img src=http://a.b>"], ["&lt;b&gt;", "a & b"]])
        #expect(made.html.contains("&lt;script&gt;x&lt;/script&gt;") && made.html.contains("&amp;lt;b&amp;gt;") && made.html.contains("a &amp; b"))
        #expect(!made.html.contains("<script") && !made.html.contains("<img"))
        #expect(made.text.hasPrefix("<script>x</script>\t"), "The words themselves stay as they are")
    }

    /// Held in both forms, because nobody can say which one an app takes.
    @Test func aFormulaStaysText() throws {
        for formula in ["=1+2", "=HYPERLINK(\"http://a.b\")", "+SUM(A1:A9)", "@SUM(A1)", "-2+3+cmd|' /C calc'!A0", "＝1+2"] {
            let made = try table([["a", "b"], ["c", formula]])
            #expect(made.text.hasSuffix("\t'" + formula) && made.holdsFormulas && made.html.contains("<td") && !made.html.contains(">=") && !made.html.contains(">+"))
        }
    }

    @Test func otherSignsStayAsTheyWere() throws {
        for words in ["-4.20", "+8.8%", "+€3,000", "-", "=", "@home", "+49 171 234", "- none", "1 = 1"] {
            let made = try table([["a", "b"], ["c", words]])
            #expect(made.text.hasSuffix("\t" + words) && !made.holdsFormulas)
            // Numbers have to stay numbers, and Excel takes the others for text.
            let isMarked = ["@home", "+49 171 234", "- none", "=", "-"].contains(words)
            #expect(made.html.contains("mso-number-format:'\\@'") == isMarked, "\(words)")
        }
    }

    @Test func cellsCannotBreakTheTable() throws {
        let made = try table([["a\tb", "c\nd"], ["e\u{202E}f\u{0}", String(repeating: "x", count: 5000)]])
        #expect(made.rows[0] == ["a b", "c d"] && made.rows[1][0] == "ef" && made.rows[1][1].count == 2000)
        #expect(try table(Array(repeating: Array(repeating: "x", count: 300), count: 3000)).rows.count == 1000)
    }

    @Test func whatIsNoTable() throws {
        #expect(PictureTable([]) == nil && PictureTable([["a", "b"]]) == nil && PictureTable([["a"], ["b"], ["c"]]) == nil)
        #expect(PictureTable([["a", "b"], ["c", "d"], ["e", ""], ["f", ""], ["g", ""]]) == nil, "A text with two short lines beside each other")
        #expect(try table([["a", "", "b"], ["", "", ""], ["c", ""], ["d", "", "e"]]).rows == [["a", "b"], ["c", ""], ["d", "e"]], "What is empty all the way is left out")
    }

    /// The importer TextEdit uses. Notes and Pages could not be tried.
    @Test @MainActor func macOSMakesATableOfIt() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        try table([["Zürich", "<b>1</b>"], ["Oslo", "2"]]).write(to: board)
        #expect(board.pasteboardItems?.count == 1 && board.string(forType: .string) == "Zürich\t<b>1</b>\nOslo\t2")
        let read = try NSAttributedString(data: try #require(board.data(forType: .html)), options: [.documentType: NSAttributedString.DocumentType.html], documentAttributes: nil)
        var cells: Set<[Int]> = []
        read.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: read.length)) { style, _, _ in
            if let cell = (style as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock { cells.insert([cell.startingRow, cell.startingColumn]) }
        }
        #expect(cells == [[0, 0], [0, 1], [1, 0], [1, 1]] && read.string.contains("Zürich") && read.string.contains("<b>1</b>"))
    }
}

@Suite struct TableGridTests {
    private func piece(_ text: String, x: CGFloat, row: CGFloat) -> TextFragment {
        TextFragment(text: text, frame: CGRect(x: x, y: row * 40, width: CGFloat(text.count) * 10, height: 20))
    }

    private func grid(_ places: [TextFragment], words: [TextFragment]? = nil) throws -> [[TableGrid.Cell]] { try #require(TableGrid(places: places, words: words ?? places)).cells }

    @Test func anEmptyCellKeepsItsPlace() throws {
        let cells = try grid([piece("Name", x: 0, row: 0), piece("2024", x: 200, row: 0), piece("2025", x: 400, row: 0), piece("Tea", x: 0, row: 1), piece("9", x: 400, row: 1)])
        #expect(cells.map { $0.map(\.text) } == [["Name", "2024", "2025"], ["Tea", "", "9"]])
        #expect(cells[1].map(\.isSure) == [true, false, true], "An empty one is looked at once more")
        #expect(cells[1][1].frame.contains(CGPoint(x: 220, y: 50)) && cells[1][1].frame.maxX < 400)
    }

    @Test func wrappedWordsStayInTheirCell() throws {
        let cells = try grid([piece("Task", x: 0, row: 0), piece("Notes", x: 200, row: 0), piece("Print", x: 0, row: 2), piece("Use the", x: 200, row: 2), piece("blue", x: 200, row: 2.6), piece("Send", x: 0, row: 4), piece("Friday", x: 200, row: 4)])
        #expect(cells.map { $0.map(\.text) } == [["Task", "Notes"], ["Print", "Use the blue"], ["Send", "Friday"]])
    }

    @Test func aHeadingIsOneCell() throws {
        let cells = try grid([piece("What we sold in the spring", x: 0, row: 0), piece("Tea", x: 0, row: 1), piece("9", x: 200, row: 1), piece("Cake", x: 0, row: 2), piece("4", x: 200, row: 2)])
        #expect(cells.map { $0.map(\.text) } == [["What we sold in the spring", ""], ["Tea", "9"], ["Cake", "4"]])
    }

    @Test func oneColumnIsNoGrid() {
        #expect(TableGrid(places: [], words: []) == nil)
        #expect(TableGrid(places: [piece("one", x: 0, row: 0), piece("two", x: 0, row: 1)], words: []) == nil)
    }
}

/// Real recognition on drawn pictures, except for the last ones.
@Suite struct TableReaderTests {
    private static let wide = [["City", "People", "Since", "Mayor", "Boats"], ["Oslo", "717,000", "1048", "Anne", "214"], ["Bergen", "291,000", "1070", "Marit", "388"], ["Molde", "32,000", "1742", "Trygve", "95"]]

    /// Apple's own request finds no table at all in this one.
    @Test func readsAWideTable() async throws {
        guard TableReader.isOffered else { return }
        let file = try CapturePictures.table(Self.wide, column: 340)
        defer { try? FileManager.default.removeItem(at: file) }
        guard case .found(let table) = await TableReader.read(file, helper: nil) else { return #expect(Bool(false), "No table") }
        #expect(table.rows == Self.wide)
    }

    @Test func grabbingTextKeepsEveryColumn() async throws {
        let file = try CapturePictures.table(Self.wide, column: 340)
        defer { try? FileManager.default.removeItem(at: file) }
        guard case .found(let reading) = await CaptureReader.read(file, as: .text, joinsLines: true, helper: nil) else { return #expect(Bool(false), "No text") }
        #expect(reading.text == Self.wide.map { $0.joined(separator: "\t") }.joined(separator: "\n") && reading.looksLikeTable)
    }

    @Test func proseIsNoTable() async throws {
        guard TableReader.isOffered else { return }
        let prose = try CapturePictures.text([.init(text: "The harbour opens at six", x: 30, y: 30), .init(text: "and closes at noon.", x: 30, y: 80)], size: CGSize(width: 600, height: 160)), blank = try CapturePictures.blank()
        defer { [prose, blank].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(await TableReader.read(prose, helper: nil) == .nothing)
        #expect(await TableReader.read(blank, helper: nil) == .nothing)
        #expect(await TableReader.read(URL(filePath: "/nowhere.png"), helper: nil) == .failed)
    }

    @Test func aSecondProcessAnswers() async throws {
        let folder = URL.temporaryDirectory.appending(path: "jpy-table-reader-\(UUID().uuidString)"), helper = folder.appending(path: "helper")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = TableReader.Answer.found(try #require(PictureTable([["a", "b"], ["c", "d"]])))
        let printed = try JSONEncoder().encode(found).base64EncodedString()
        for (script, expected) in [("[ \"$*\" = '--read-table /a b.png' ] && echo \(printed) | base64 -D", found), ("exit 1", .failed), ("echo nonsense", .failed)] {
            try Data("#!/bin/sh\n\(script)\n".utf8).write(to: helper)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
            #expect(await TableReader.read(URL(filePath: "/a b.png"), helper: helper) == expected)
        }
    }
}
