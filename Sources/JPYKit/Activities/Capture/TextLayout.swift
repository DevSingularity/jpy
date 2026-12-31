import CoreGraphics
import Foundation

/// A piece of recognized text, in pixels from the top left.
struct TextFragment: Equatable {
    var text: String
    var frame: CGRect
}

/// Puts recognized pieces back in reading order, with the breaks, columns and indentation they had.
enum TextLayout {
    struct Result: Equatable {
        var text = ""
        var isCode = false
    }

    static func arrange(_ fragments: [TextFragment], joinsLines: Bool) -> Result {
        let height = median(fragments.map(\.frame.height))
        guard height > 0 else { return Result() }
        var rest = rows(fragments)[...]
        var parts: [Result] = []
        var plain: [Row] = []
        func flush() {
            if !plain.isEmpty { parts.append(block(plain, joinsLines: joinsLines)) }
            plain = []
        }
        while let first = rest.first {
            if let (count, gutter) = columns(in: rest, height: height) {
                flush()
                let all = rest.prefix(count).flatMap(\.fragments)
                parts.append(block(rows(all.filter { $0.frame.midX < gutter }), joinsLines: joinsLines))
                parts.append(arrange(all.filter { $0.frame.midX >= gutter }, joinsLines: joinsLines))
                rest = rest.dropFirst(count)
            } else {
                plain.append(first)
                rest = rest.dropFirst()
            }
        }
        flush()
        return Result(text: parts.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n"), isCode: !parts.isEmpty && parts.allSatisfy(\.isCode))
    }

    // MARK: Rows

    private struct Row {
        var fragments: [TextFragment]
        var frame: CGRect { fragments.dropFirst().reduce(fragments[0].frame) { $0.union($1.frame) } }
    }

    private static func rows(_ fragments: [TextFragment]) -> [Row] {
        fragments.sorted { $0.frame.midY < $1.frame.midY }.reduce(into: [Row]()) { (rows: inout [Row], fragment: TextFragment) in
            if let last = rows.last?.fragments.last, fragment.frame.midY - last.frame.midY < min(last.frame.height, fragment.frame.height) / 2 {
                rows[rows.count - 1].fragments.append(fragment)
            } else {
                rows.append(Row(fragments: [fragment]))
            }
        }
        .map { Row(fragments: $0.fragments.sorted { $0.frame.minX < $1.frame.minX }) }
    }

    // MARK: Columns

    /// How many of the first rows share an empty strip with prose on both sides, and where it is.
    /// Short cells on both sides are a table, which reads better row by row.
    private static func columns(in rows: ArraySlice<Row>, height: CGFloat) -> (rows: Int, gutter: CGFloat)? {
        var best: (Int, CGFloat)?
        var all: [TextFragment] = [], covered: [ClosedRange<CGFloat>] = [], longOnes = 0
        for (index, row) in rows.enumerated() {
            all += row.fragments
            covered = merged(covered + row.fragments.map { $0.frame.minX...$0.frame.maxX })
            longOnes += row.fragments.count { $0.text.count >= prose }
            // Two sides of prose have at least two long pieces each. Tables stop here, which keeps a full display quick.
            guard index >= 2, longOnes >= 4 else { continue }
            guard let gutter = gutter(between: covered, height: height) else {
                if best != nil { break }
                continue
            }
            let sides: [[TextFragment]] = [all.filter { $0.frame.midX < gutter }, all.filter { $0.frame.midX >= gutter }]
            if sides.allSatisfy({ (side: [TextFragment]) -> Bool in side.count >= 3 && median(side.map { CGFloat($0.text.count) }) >= CGFloat(prose) }) { best = (index + 1, gutter) }
        }
        return best
    }

    /// Letters in a piece of running text.
    private static let prose = 18

    /// From left to right, without overlaps.
    private static func merged(_ spans: [ClosedRange<CGFloat>]) -> [ClosedRange<CGFloat>] {
        spans.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { (all: inout [ClosedRange<CGFloat>], span: ClosedRange<CGFloat>) in
            if let last = all.last, span.lowerBound <= last.upperBound { all[all.count - 1] = last.lowerBound...max(last.upperBound, span.upperBound) } else { all.append(span) }
        }
    }

    /// The middle of the widest empty strip.
    private static func gutter(between covered: [ClosedRange<CGFloat>], height: CGFloat) -> CGFloat? {
        var widest: (gap: CGFloat, middle: CGFloat)?
        for (left, right) in zip(covered, covered.dropFirst()) {
            let gap = right.lowerBound - left.upperBound
            if gap > height, gap > widest?.gap ?? 0 { widest = (gap, left.upperBound + gap / 2) }
        }
        return widest?.middle
    }

    // MARK: Lines

    private static func block(_ rows: [Row], joinsLines: Bool) -> Result {
        guard !rows.isEmpty else { return Result() }
        let isCode = looksLikeCode(rows)
        let fragments: [TextFragment] = rows.flatMap(\.fragments).filter { !$0.text.isEmpty }
        let character = median(fragments.map { $0.frame.width / CGFloat($0.text.count) })
        let left = rows.map(\.frame.minX).min() ?? 0, right = rows.map(\.frame.maxX).max() ?? 0
        let pitches: [CGFloat] = zip(rows, rows.dropFirst()).map { $1.frame.midY - $0.frame.midY }
        let pitch = median(pitches)

        var text = ""
        for (index, row) in rows.enumerated() {
            let line = isCode ? columnsKept(row, from: left, character: character) : cells(row)
            guard index > 0 else { text = line; continue }
            let hasGap = pitches[index - 1] > pitch * 1.5
            let previous = rows[index - 1]
            if joinsLines, !isCode, !hasGap, previous.fragments.count == 1, row.fragments.count == 1,
               wraps(previous, into: line, right: right, character: character) {
                join(line, to: &text)
            } else {
                text += (hasGap ? "\n\n" : "\n") + line
            }
        }
        return Result(text: isCode ? zeros(in: text) : text, isCode: isCode)
    }

    /// Code fonts strike their zero through, which reads as a Nordic letter.
    private static func zeros(in code: String) -> String {
        code.replacing(#/\b[0-9Øø]+\b/#.wordBoundaryKind(.simple)) { $0.output.replacing(#/[Øø]/#, with: "0") }
    }

    /// Spaces stand for the distance from the left edge, so indentation and aligned comments survive.
    private static func columnsKept(_ row: Row, from left: CGFloat, character: CGFloat) -> String {
        row.fragments.reduce(into: "") { (line: inout String, fragment: TextFragment) in
            let column = Int(((fragment.frame.minX - left) / character).rounded())
            line += String(repeating: " ", count: max(line.isEmpty ? 0 : 1, column - line.count)) + fragment.text
        }
    }

    /// Tabs between cells, which spreadsheets split again.
    private static func cells(_ row: Row) -> String {
        zip(row.fragments, row.fragments.dropFirst()).reduce(into: row.fragments[0].text) { (line: inout String, pair: (TextFragment, TextFragment)) in
            let isWide = pair.1.frame.minX - pair.0.frame.maxX > pair.0.frame.height
            line += (isWide ? "\t" : " ") + pair.1.text
        }
    }

    private static func looksLikeCode(_ rows: [Row]) -> Bool {
        guard rows.count > 1 else { return false }
        let lines = rows.map { $0.fragments.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
        let hits = lines.filter { (line: String) -> Bool in
            line.last.map { "{};)]>".contains($0) } == true
                || line.contains(#/^(//|#|import |let |var |const |func |def |return |if |for |while |class |struct |<\/?\w+)/#)
                || line.contains(#/\w\(|=>|->|==|:=| = /#)
        }
        return Double(hits.count) >= Double(rows.count) * 0.6
    }

    /// A line broke only for lack of room when the next word would not have fitted.
    private static func wraps(_ row: Row, into next: String, right: CGFloat, character: CGFloat) -> Bool {
        guard !next.contains(#/^([•·▪◦‣\-*\u{2013}]|\d{1,3}[.)])\s/#) else { return false }
        let word = next.prefix { !$0.isWhitespace }
        return row.frame.maxX + CGFloat(word.count + 1) * character > right
    }

    private static func join(_ line: String, to text: inout String) {
        let isHyphenated = text.hasSuffix("-") && text.dropLast().last?.isLetter == true && line.first?.isLowercase == true
        if isHyphenated { text.removeLast() } else { text += " " }
        text += line
    }

    private static func median(_ values: [CGFloat]) -> CGFloat {
        values.isEmpty ? 0 : values.sorted()[values.count / 2]
    }
}
