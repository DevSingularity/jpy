import AppKit

/// A table read from a picture, for spreadsheets and documents. The words come from outside, so nothing in them may act.
struct PictureTable: Codable, Equatable, Sendable {
    let rows: [[String]]

    private static let most = (rows: 1000, columns: 100, letters: 2000)

    /// nil for anything smaller than two by two, or with hardly more than one column filled.
    init?(_ raw: [[String]]) {
        let cells = raw.prefix(Self.most.rows).map { $0.prefix(Self.most.columns).map(Self.clean) }.filter { row in row.contains { !$0.isEmpty } }
        let width = cells.map(\.count).max() ?? 0
        let used = (0..<width).filter { column in cells.contains { $0.indices.contains(column) && !$0[column].isEmpty } }
        let rows = cells.map { row in used.map { row.indices.contains($0) ? row[$0] : "" } }
        let full = rows.count { row in row.count { !$0.isEmpty } > 1 }
        guard full > 1, full * 2 >= rows.count else { return nil }
        self.rows = rows
    }

    /// A line break in a cell is only where the picture had no more room.
    private static func clean(_ cell: String) -> String {
        let seen = CaptureReading(kind: .text, String(cell.prefix(most.letters)))?.text ?? ""
        return seen.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Tabs between cells, which spreadsheets split again.
    var text: String { rows.map { $0.map(Self.held).joined(separator: "\t") }.joined(separator: "\n") }

    /// Notes, Pages, Numbers and Excel make a table of it.
    var html: String {
        let body = rows.map { row in "<tr>" + row.map(Self.cell).joined() + "</tr>" }.joined()
        return "<meta charset=\"utf-8\"><table>\(body)</table>"
    }

    /// Some cells got a mark in front, which people should know.
    var holdsFormulas: Bool { rows.joined().contains(where: Self.isFormula) }

    func write(to pasteboard: NSPasteboard) {
        pasteboard.setString(text, forType: .string)
        pasteboard.setString(html, forType: .html)
    }

    // MARK: Cells

    /// What a spreadsheet would run, such as one that sends other cells to a website.
    private static func isFormula(_ cell: String) -> Bool {
        guard let first = cell.first else { return false }
        return "=＝".contains(first) && cell.count > 1 || "+-@＋－＠".contains(first) && cell.contains(#/\w\(|\|/#)
    }

    /// The apostrophe is how people type a formula as text themselves.
    static func held(_ cell: String) -> String { isFormula(cell) ? "'" + cell : cell }

    private static func cell(_ cell: String) -> String {
        // Excel would take "@home" or "+49 171" for a sum too. This is its own way to say text.
        let isText = cell.first.map { "=+-@".contains($0) } == true && cell.wholeMatch(of: #/[+\-]\p{Sc}?\d[\d.,]*\s?%?/#) == nil
        let words = held(cell).replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;").replacing("\"", with: "&quot;")
        return (isText ? "<td style=\"mso-number-format:'\\@'\">" : "<td>") + words + "</td>"
    }
}
