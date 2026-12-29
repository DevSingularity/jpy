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
        var items: [Item] = []
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byLines]) { line, range, _, _ in
            guard let line, let match = line.prefixMatch(of: #/([ \t]*)- \[([ xX])\] /#) else { return }
            let start = range.location + match.1.utf16.count
            items.append(Item(mark: NSRange(location: start, length: 5),
                              words: NSRange(location: start + 6, length: NSMaxRange(range) - start - 6),
                              isDone: match.2 != " "))
        }
        return items
    }

    static func item(at index: Int, in text: String) -> Item? {
        items(in: text).first { NSLocationInRange(index, $0.mark) }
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
}
