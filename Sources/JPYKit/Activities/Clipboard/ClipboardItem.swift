import CryptoKit
import Foundation

struct ClipboardSource: Equatable, Sendable {
    /// nil when the copy came from another device or an unknown app.
    var bundleID: String?
    var name: String

    static let unknown = ClipboardSource(bundleID: nil, name: "Unknown app")
    static let otherDevice = ClipboardSource(bundleID: nil, name: "Another device")
    /// Text that was changed here before it was pasted.
    static let edited = ClipboardSource(bundleID: nil, name: "Edited in jpy")
}

/// One copy in the history. Long text is cut here and read whole from the store when needed.
struct ClipboardItem: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case text, link, color, image, file }

    static let excerptLength = 16_384

    /// Hash of the content, so the same copy always has the same id.
    let id: String
    let kind: Kind
    private(set) var text: String
    var isTruncated = false
    var files: [String] = []
    /// File name inside the store's image folder.
    var image: String?
    var width = 0
    var height = 0
    var bytes = 0
    var words = 0
    var isRich = false
    /// Text recognised in an image. nil until it has been looked at.
    var found: String? { didSet { fold() } }
    /// What a QR code in an image says. nil until it has been looked at, empty when there is none.
    var code: String? { didSet { fold() } }
    /// Given by the person, shown instead of the content.
    var name: String? { didSet { fold() } }
    var source: ClipboardSource
    var date: Date
    /// When it was last pasted or copied from here. Only kept while used copies move up.
    var used: Date?
    var isPinned = false
    /// Which named group a pinned copy is in.
    var group: UUID?
    private(set) var searchText: [UInt8] = []

    init(id: String, kind: Kind, text: String, files: [String] = [], found: String? = nil, source: ClipboardSource, date: Date) {
        self.id = id
        self.kind = kind
        self.text = text
        self.files = files
        self.found = found
        self.source = source
        self.date = date
        fold()
    }

    /// Where it stands in the history.
    var place: Date { max(date, used ?? date) }

    static func hash(_ kind: Kind, _ content: Data) -> String {
        var hasher = SHA256()
        // Links, colours and text share a prefix because all three are plain strings.
        hasher.update(data: Data((kind == .image || kind == .file ? kind.rawValue : "string").utf8))
        hasher.update(data: content)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private mutating func fold() {
        let names = files.map { ($0 as NSString).lastPathComponent }
        searchText = ClipboardRanking.fold(([name ?? "", text] + names + [found ?? "", code ?? ""]).filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    var title: String {
        if let name { return name }
        switch kind {
        case .text, .color:
            // Only the start is worth trimming: some copies are very long.
            return String(text.prefix(400)).split(whereSeparator: \.isNewline).lazy
                .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? "Text"
        case .link:
            return text.replacing(#/^https?://(www\.)?/#.ignoresCase(), with: "")
        case .image:
            return width > 0 ? "Image, \(width) x \(height)" : "Image"
        case .file:
            let first = files.first.map { ($0 as NSString).lastPathComponent } ?? "File"
            return files.count > 1 ? "\(first) and \(files.count - 1) more" : first
        }
    }

    var kindName: String {
        switch kind {
        case .text: isRich ? "Styled text" : "Text"
        case .link: "Link"
        case .color: "Colour"
        case .image: "Image"
        case .file: files.count > 1 ? "\(files.count) files" : "File"
        }
    }
}

/// Everything needed to put a copy back on the pasteboard.
struct ClipboardPayload: Equatable, Sendable {
    struct Rich: Codable, Equatable, Sendable {
        var type: String
        var data: Data
    }

    var text = ""
    /// Every styled version that came with the text. Some apps only read one of them.
    var rich: [Rich] = []
    var image: Data?
}

struct ClipboardEntry: Sendable {
    var item: ClipboardItem
    var payload: ClipboardPayload
}

enum ClipboardRetention {
    static let imageLimit = 500_000_000

    /// Copies nobody made or used for a while, those past the limit, and the oldest images once they take too much space. Pinned items always stay.
    static func expired(_ items: [ClipboardItem], days: Int, limit: Int = 0, now: Date, imageLimit: Int = imageLimit) -> Set<String> {
        let cutoff = days > 0 ? now.addingTimeInterval(-Double(days) * 86_400) : .distantPast
        var imageBytes = items.reduce(0) { $1.kind == .image && $1.isPinned ? $0 + $1.bytes : $0 }
        var expired = Set<String>(), kept = 0
        // The history is kept in this order, and sorting all of it for each new copy takes longer than a frame.
        let isOrdered = items.indices.dropFirst().allSatisfy { items[$0 - 1].place >= items[$0].place }
        for item in isOrdered ? items : items.sorted(by: { $0.place > $1.place }) where !item.isPinned {
            if item.kind == .image { imageBytes += item.bytes }
            if item.place < cutoff || (limit > 0 && kept >= limit) || (item.kind == .image && imageBytes > imageLimit) { expired.insert(item.id) } else { kept += 1 }
        }
        return expired
    }
}
