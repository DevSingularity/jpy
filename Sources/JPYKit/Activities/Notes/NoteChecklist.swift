import Foundation

/// Lists written as plain text: "- [ ] milk" is something to do, "- [x] milk" is done.
enum NoteChecklist {
    struct Item: Equatable {
        /// The five characters "- [ ]".
        var mark: NSRange
        /// The words after it.
        var words: NSRange
        var isDone: Bool
    }

    static func items(in text: String) -> [Item] {
        let string = text as NSString
        var items: [Item] = [], from = 0
        // Every key asks this about the whole note, so it jumps from mark to mark instead of reading each line.
        while from < string.length {
            let start = string.range(of: "- [", options: .literal, range: NSRange(location: from, length: string.length - from)).location
            guard start != NSNotFound, start + 6 <= string.length else { break }
            from = start + 3
            let state = string.substring(with: NSRange(location: start + 3, length: 1))
            guard [" ", "x", "X"].contains(state), string.substring(with: NSRange(location: start + 4, length: 2)) == "] " else { continue }
            var line = 0, end = 0
            string.getLineStart(&line, end: nil, contentsEnd: &end, for: NSRange(location: start, length: 0))
            guard (line..<start).allSatisfy({ [32, 9].contains(string.character(at: $0)) }) else { continue }
            items.append(Item(mark: NSRange(location: start, length: 5), words: NSRange(location: start + 6, length: end - start - 6), isDone: state != " "))
            from = end
        }
        return items
    }

    /// What Return does at the end of a list line: the start of the next line, or nil to leave the list.
    enum Continuation: Equatable { case insert(String), end(NSRange) }

    static func continuation(at cursor: Int, in text: String) -> Continuation? {
        let string = text as NSString
        guard cursor <= string.length else { return nil }
        let line = string.lineRange(for: NSRange(location: cursor, length: 0))
        let before = string.substring(with: NSRange(location: line.location, length: cursor - line.location))
        guard let match = before.prefixMatch(of: #/([ \t]*)(- \[[ xX]\] |[-*] )/#) else { return nil }
        let isEmpty = string.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines) == match.2.trimmingCharacters(in: .whitespaces)
        if isEmpty { return .end(NSRange(location: line.location, length: cursor - line.location)) }
        let isCheckbox = match.2.contains("[")
        return .insert("\n" + match.1 + (isCheckbox ? "- [ ] " : String(match.2)))
    }

    /// The words of a line without a box, bullet or number, and the space before them.
    private static func parts(of line: String) -> (indent: String, words: String, isItem: Bool) {
        guard let match = line.prefixMatch(of: #/([ \t]*)(- \[[ xX]\] |[-*•] |\d+[.)] )?/#) else { return ("", line, false) }
        return (String(match.1), String(line[match.range.upperBound...]), match.2?.contains("[") == true)
    }

    /// Turns lines into things to tick, or back into plain lines when all of them already are.
    static func toggled(_ lines: String) -> String {
        let all = lines.components(separatedBy: "\n"), full = all.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if full.isEmpty { return all.count == 1 ? lines + "- [ ] " : lines }
        let isList = full.allSatisfy { parts(of: $0).isItem }
        return all.map { line in
            let (indent, words, isItem) = parts(of: line)
            if isList { return isItem ? indent + words : line }
            return isItem || line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? line : indent + "- [ ] " + words
        }.joined(separator: "\n")
    }

    /// Several lines pasted into an item become items of their own. nil when a plain paste will do.
    static func pasted(_ text: String, at cursor: Int, in note: String) -> String? {
        let lines = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let string = note as NSString
        guard lines.count > 1, cursor <= string.length else { return nil }
        let line = string.lineRange(for: NSRange(location: cursor, length: 0))
        let before = string.substring(with: NSRange(location: line.location, length: cursor - line.location)), (indent, _, isItem) = parts(of: before)
        guard isItem else { return nil }
        let items = lines.map { line in parts(of: line) }
        return items[0].words + zip(lines, items).dropFirst().map { line, item in
            "\n" + indent + (item.isItem ? line.trimmingCharacters(in: .whitespaces) : "- [ ] " + item.words)
        }.joined()
    }
}
