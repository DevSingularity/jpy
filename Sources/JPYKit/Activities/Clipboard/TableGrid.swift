import CoreGraphics

/// Rows and columns in a picture, in pixels from the top left.
struct TableGrid {
    struct Cell: Equatable {
        var text = ""
        /// Otherwise the place gets a closer look.
        var isSure = false
        var frame: CGRect
    }

    private(set) var cells: [[Cell]]

    /// `places` say where something stands, with a rough idea of what. `words` were read well, and do not always say where a column ends.
    init?(places: [TextFragment], words: [TextFragment]) {
        let height = TextLayout.median(places.map(\.frame.height))
        let lines = TextLayout.rows(places).map(\.fragments), several = lines.filter { $0.count > 1 }
        let spans: [ClosedRange<CGFloat>] = several.joined().map { $0.frame.minX...$0.frame.maxX }
        let main = Self.columns(spans, crossings: several.count / 10, gap: height * 0.4)
        // A column with hardly anything in it is one too.
        let columns = (main + Self.columns(spans.filter { span in !main.contains { $0.overlaps(span) } }, crossings: 0, gap: height * 0.4)).sorted { $0.lowerBound < $1.lowerBound }
        guard columns.count > 1 else { return nil }
        let middles = zip(columns, columns.dropFirst()).map { ($0.upperBound + $1.lowerBound) / 2 }
        func column(of piece: TextFragment) -> Int { middles.count { $0 < piece.frame.midX } }
        // Vision needs some room around the words, and none of the next column.
        let sides: [ClosedRange<CGFloat>] = columns.indices.map { place in
            let left = place > 0 ? columns[place].lowerBound - middles[place - 1] : height, right = place < middles.count ? middles[place] - columns[place].upperBound : height
            return columns[place].lowerBound - min(left, height)...columns[place].upperBound + min(right, height)
        }
        cells = lines.map { line in
            let top = line.map(\.frame.minY).min() ?? 0, bottom = line.map(\.frame.maxY).max() ?? 0
            let here = words.filter { (top...bottom).contains($0.frame.midY) }.sorted { $0.frame.minX < $1.frame.minX }
            let frames = sides.map { CGRect(x: $0.lowerBound, y: top - height * 0.5, width: $0.upperBound - $0.lowerBound, height: bottom - top + height) }
            // Words without a gap over several columns are a heading, which is one cell.
            let isSentence = zip(line, line.dropFirst()).allSatisfy { $1.frame.minX - $0.frame.maxX < height * 0.5 }
            if isSentence, columns.count(where: { column in line.contains { $0.frame.maxX > column.lowerBound && $0.frame.minX < column.upperBound } }) > 1 {
                return frames.indices.map { Cell(text: $0 == 0 ? (here.isEmpty ? line : here).map(\.text).joined(separator: " ") : "", isSure: true, frame: frames[$0]) }
            }
            return frames.indices.map { place in
                let read = here.filter { column(of: $0) == place }, rough = line.filter { column(of: $0) == place }
                return Cell(text: (read.isEmpty ? rough : read).map(\.text).joined(separator: " "), isSure: !read.isEmpty, frame: frames[place])
            }
        }
        joinWrapped()
    }

    func filled(_ look: (CGRect) -> String) -> [[String]] {
        cells.map { row in
            row.map { cell in
                guard !cell.isSure else { return cell.text }
                let closer = look(cell.frame)
                return closer.isEmpty ? cell.text : closer
            }
        }
    }

    /// A line that starts with nothing and stands closer than rows do goes on with the cells above it.
    private mutating func joinWrapped() {
        let starts = cells.filter { !$0[0].text.isEmpty }.map { $0[0].frame.midY }
        let pitch = TextLayout.median(zip(starts, starts.dropFirst()).map { $1 - $0 })
        var last = -CGFloat.infinity
        cells = cells.reduce(into: []) { rows, line in
            let middle = line[0].frame.midY
            if !rows.isEmpty, line[0].text.isEmpty, middle - last < pitch * 0.75 {
                for (place, cell) in line.enumerated() where !cell.text.isEmpty {
                    rows[rows.count - 1][place].text += (rows[rows.count - 1][place].text.isEmpty ? "" : " ") + cell.text
                    rows[rows.count - 1][place].isSure = true
                }
            } else {
                rows.append(line)
            }
            last = middle
        }
    }

    /// What lies between the strips that at most `crossings` pieces reach over.
    private static func columns(_ spans: [ClosedRange<CGFloat>], crossings: Int, gap: CGFloat) -> [ClosedRange<CGFloat>] {
        let edges = (spans.map { ($0.lowerBound, 1) } + spans.map { ($0.upperBound, -1) }).sorted { $0 < $1 }
        var columns: [ClosedRange<CGFloat>] = [], start: CGFloat?, open = 0
        for (place, change) in edges {
            open += change
            if open > crossings, start == nil {
                start = place
            } else if open <= crossings, let first = start {
                if let last = columns.last, first - last.upperBound < gap { columns[columns.count - 1] = last.lowerBound...place } else { columns.append(first...place) }
                start = nil
            }
        }
        return columns
    }
}
