import Foundation

/// Finds the places in a JSON file, so lines can go in and out while every other byte stays as it is.
struct JSONText {
    struct Problem: Error {}

    struct Item {
        var key: String?
        /// From the key, or from the value in an array.
        var range: Range<Int>
        var value: Value
    }

    struct Value {
        enum Kind { case object, array, other }
        var kind: Kind
        var range: Range<Int>
        var items: [Item] = []

        subscript(key: String) -> Item? { items.first { $0.key == key } }
    }

    private(set) var bytes: [UInt8]
    private(set) var root: Value

    init(_ data: Data) throws {
        bytes = Array(data)
        root = try Self.parse(bytes)
    }

    var data: Data { Data(bytes) }

    func object(_ value: Value) -> Any? {
        try? JSONSerialization.jsonObject(with: Data(bytes[value.range]), options: .fragmentsAllowed)
    }

    /// Adds as the last item, in the style of the ones already there. What an empty container held stays behind the item.
    mutating func append(_ text: String, to container: Value) throws {
        if let last = container.items.last {
            let indent = lineStart(before: last.range.lowerBound)
            try insert("," + (indent.map { "\n" + $0 } ?? " ") + text, at: last.range.upperBound)
        } else {
            try insert(text, at: container.range.lowerBound + 1)
        }
    }

    /// True for a container that was empty before `append` filled it.
    func wasEmpty(_ container: Value) -> Bool { container.items.first?.range.lowerBound == container.range.lowerBound + 1 }

    /// Takes the only item out and leaves the container as it was.
    mutating func empty(_ container: Value) throws {
        guard let item = container.items.first, container.items.count == 1 else { throw Problem() }
        bytes.removeSubrange(item.range)
        root = try Self.parse(bytes)
    }

    /// White space for a new item, and one step deeper.
    func indents(in container: Value) -> (item: String, step: String) {
        let item = container.items.last.flatMap { lineStart(before: $0.range.lowerBound) } ?? indentation(at: container.range.lowerBound)
        return (item, item.contains("\t") ? "\t" : "  ")
    }

    mutating func remove(_ index: Int, from container: Value) throws {
        let items = container.items
        guard items.count > 1 else { throw Problem() }
        let range = if index > 0 { items[index - 1].range.upperBound..<items[index].range.upperBound }
            else { items[0].range.lowerBound..<items[1].range.lowerBound }
        bytes.removeSubrange(range)
        root = try Self.parse(bytes)
    }

    private mutating func insert(_ text: String, at position: Int) throws {
        bytes.insert(contentsOf: Array(text.utf8), at: position)
        root = try Self.parse(bytes)
    }

    /// The white space before a position when nothing else is on its line.
    private func lineStart(before position: Int) -> String? {
        var start = position
        while start > 0, bytes[start - 1] == 0x20 || bytes[start - 1] == 0x09 { start -= 1 }
        guard start > 0, bytes[start - 1] == 0x0A else { return nil }
        return String(decoding: bytes[start..<position], as: UTF8.self)
    }

    private func indentation(at position: Int) -> String {
        let start = bytes[..<position].lastIndex(of: 0x0A).map { $0 + 1 } ?? 0
        return String(decoding: bytes[start...].prefix { $0 == 0x20 || $0 == 0x09 }, as: UTF8.self)
    }

    private static func parse(_ bytes: [UInt8]) throws -> Value {
        // The system decides what valid JSON is. The scan only finds positions.
        guard (try? JSONSerialization.jsonObject(with: Data(bytes))) != nil else { throw Problem() }
        var scan = Scan(bytes: bytes)
        let value = try scan.value(depth: 0)
        scan.skipSpace()
        guard scan.position == bytes.count else { throw Problem() }
        return value
    }

    private struct Scan {
        let bytes: [UInt8]
        var position = 0

        mutating func skipSpace() {
            while position < bytes.count, bytes[position] <= 0x20 { position += 1 }
        }

        private func byte() throws -> UInt8 {
            guard position < bytes.count else { throw Problem() }
            return bytes[position]
        }

        mutating func value(depth: Int) throws -> Value {
            guard depth < 200 else { throw Problem() }
            skipSpace()
            let start = position
            switch try byte() {
            case UInt8(ascii: "{"): return try container(.object, end: UInt8(ascii: "}"), depth: depth)
            case UInt8(ascii: "["): return try container(.array, end: UInt8(ascii: "]"), depth: depth)
            case UInt8(ascii: "\""): try skipString()
            default:
                while position < bytes.count, !" \t\n\r,]}:".utf8.contains(bytes[position]) { position += 1 }
                guard position > start else { throw Problem() }
            }
            return Value(kind: .other, range: start..<position)
        }

        private mutating func container(_ kind: Value.Kind, end: UInt8, depth: Int) throws -> Value {
            let start = position
            var items: [Item] = []
            var keys: Set<String> = []
            position += 1
            skipSpace()
            while try byte() != end {
                if !items.isEmpty {
                    guard try byte() == UInt8(ascii: ",") else { throw Problem() }
                    position += 1
                    skipSpace()
                }
                let itemStart = position
                var key: String?
                if kind == .object {
                    try skipString()
                    let raw = bytes[itemStart..<position]
                    let name = raw.contains(UInt8(ascii: "\\")) ? try JSONDecoder().decode(String.self, from: Data(raw))
                        : String(decoding: raw.dropFirst().dropLast(), as: UTF8.self)
                    // With two of the same key nobody can tell which one a tool reads.
                    guard keys.insert(name).inserted else { throw Problem() }
                    key = name
                    skipSpace()
                    guard try byte() == UInt8(ascii: ":") else { throw Problem() }
                    position += 1
                }
                let value = try value(depth: depth + 1)
                items.append(Item(key: key, range: itemStart..<position, value: value))
                skipSpace()
            }
            position += 1
            return Value(kind: kind, range: start..<position, items: items)
        }

        private mutating func skipString() throws {
            guard try byte() == UInt8(ascii: "\"") else { throw Problem() }
            position += 1
            while try byte() != UInt8(ascii: "\"") { position += try byte() == UInt8(ascii: "\\") ? 2 : 1 }
            position += 1
        }
    }
}
