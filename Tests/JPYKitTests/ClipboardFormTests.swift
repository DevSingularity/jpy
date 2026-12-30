import AppKit
import Testing
@testable import JPYKit

@Suite struct ClipboardFormTests {
    private func forms(_ kind: ClipboardItem.Kind, _ text: String, files: [String] = [], found: String? = nil) -> [String: String] {
        let item = ClipboardItem(id: "a", kind: kind, text: text, files: files, found: found, source: .unknown, date: .now)
        return Dictionary(uniqueKeysWithValues: ClipboardForm.all(for: item).map { ($0.form.title, $0.text) })
    }

    @Test func coloursInEveryNotation() {
        #expect(forms(.color, "#FF6B2C") == ["RGB": "rgb(255, 107, 44)", "HSL": "hsl(18, 100%, 59%)", "SwiftUI": "Color(red: 1.000, green: 0.420, blue: 0.173)"])
        #expect(forms(.color, "rgb(255, 107, 44)")["Hex"] == "#FF6B2C")
    }

    @Test func linksWithoutTracking() {
        let found = forms(.link, "https://www.example.com/a%20b?id=4&utm_source=mail&q=x%2By&fbclid=abc#top")
        #expect(found["Without tracking"] == "https://www.example.com/a%20b?id=4&q=x%2By#top")
        #expect(found["Only the site"] == "example.com" && found["Markdown link"]?.hasPrefix("[example.com](https://") == true)
        #expect(forms(.link, "https://example.com/?utm_medium=x")["Without tracking"] == "https://example.com/")
        #expect(forms(.link, "https://example.com/?ref=home")["Without tracking"] == nil, "Only what is known to track goes")
    }

    @Test func filesForTerminal() {
        let found = forms(.file, "", files: ["/tmp/It's here.pdf", "/tmp/b.txt"])
        #expect(found["Names"] == "It's here.pdf\nb.txt" && found["Paths for Terminal"] == #"'/tmp/It'\''s here.pdf' '/tmp/b.txt'"#)
    }

    @Test func textInOtherShapes() {
        let found = forms(.text, "First line\n  second line\n\nthird")
        #expect(found["On one line"] == "First line second line third" && found["As a list"] == "- First line\n- second line\n- third")
        #expect(forms(.text, "HELLO").keys.sorted() == ["Small letters", "Title case"])
        #expect(forms(.image, "", found: "Two\nlines")["On one line"] == "Two lines")
        #expect(forms(.image, "", found: "").isEmpty)
    }

    @Test func jsonKeepsItsOrderAndNumbers() throws {
        let short = #"{"b":12345678901234567890.10,"a":[1,{"x":"a \"b\" , {"}],"e":{},"l":[]}"#
        let laidOut = try #require(forms(.text, short)["JSON laid out"])
        #expect(laidOut == """
        {
          "b": 12345678901234567890.10,
          "a": [
            1,
            {
              "x": "a \\"b\\" , {"
            }
          ],
          "e": {},
          "l": []
        }
        """)
        #expect(forms(.text, laidOut)["JSON on one line"] == short)
        #expect(forms(.text, "{not json}")["JSON laid out"] == nil)
    }

    @Test func severalAsOneText() {
        #expect(ClipboardJoin.allCases.map { $0.joined(["a", "b"]) } == ["a, b", "a b", "a\n\nb", "- a\n- b", "1. a\n2. b"])
    }
}
