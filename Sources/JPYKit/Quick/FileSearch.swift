import CoreServices
import Foundation

struct FileEntry: Equatable, Sendable {
    var path: String
    var lastUsed: Date?
    var isFolder = false

    var name: String { (path as NSString).lastPathComponent }
    /// Folders that tools fill, and people too. What nobody opened there goes last instead of away.
    var isLikelyBuilt: Bool { lastUsed == nil && path.split(separator: "/").dropLast().contains { Self.built.contains(String($0)) } }
    private static let built: Set<String> = ["build", "dist", "target", "out", "obj", "vendor", "Pods", "Carthage", "coverage", "venv"]

    /// The same in each copy of a project: the name and two folders above it. Documents have none, because two clients can both have Invoices/March.pdf.
    var copyKey: String? { Self.documents.contains((path as NSString).pathExtension.lowercased()) ? nil : path.split(separator: "/").suffix(3).joined(separator: "/") }
    private static let documents: Set<String> = ["pdf", "doc", "docx", "xls", "xlsx", "csv", "ppt", "pptx", "pages", "numbers", "key", "rtf", "txt"]

    /// "~/Documents/Work", so two files with one name can be told apart.
    var folder: String { ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath }
}

/// A file with what each key asks about it, worked out once when it is found.
struct FileCandidate: Sendable {
    let file: FileEntry
    let text: SearchText
    let isLikelyBuilt: Bool

    init(_ file: FileEntry) {
        self.file = file
        text = SearchText(file.name)
        isLikelyBuilt = file.isLikelyBuilt
    }

    /// Ten checkouts of a project hold ten files nobody can tell apart. One stands for those nobody opened.
    static func list(_ files: [FileEntry]) -> [FileCandidate] {
        let opened = files.filter { $0.lastUsed != nil }
        var known = Set(opened.compactMap(\.copyKey))
        let others = files.filter { $0.lastUsed == nil }.map { (file: $0, length: $0.path.count) }.sorted { ($0.length, $0.file.path) < ($1.length, $1.file.path) }.map(\.file)
        return (opened + others.filter { $0.copyKey.map { known.insert($0).inserted } ?? true }).map(FileCandidate.init)
    }
}

/// Finds files by name. Replaced in tests.
protocol FileFinder: Sendable {
    /// `opened` limits the search to files someone has opened, which is both quicker and more often right.
    func files(named words: [String], opened: Bool) async -> [FileEntry]
}

/// Asks the Spotlight index. It reads no file, so macOS asks for nothing. An actor, so searches never pile up.
actor SpotlightFiles: FileFinder {
    private static let limit = 300

    func files(named words: [String], opened: Bool) -> [FileEntry] {
        guard !Task.isCancelled, let filter = Self.filter(words, opened: opened),
              let query = MDQueryCreate(nil, filter as CFString, [kMDItemLastUsedDate, kMDItemContentType] as CFArray, nil) else { return [] }
        MDQuerySetSearchScope(query, [kMDQueryScopeHome] as CFArray, 0)
        MDQuerySetMaxCount(query, Self.limit)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            guard let pointer = MDQueryGetResultAtIndex(query, index) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(pointer).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, Self.isWanted(path) else { return nil }
            // The query has these at hand. Asking the item goes to the index again, a millisecond for each file.
            func value(_ name: CFString) -> Any? {
                MDQueryGetAttributeValueOfResultAtIndex(query, name, index).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
            }
            return FileEntry(path: path, lastUsed: value(kMDItemLastUsedDate) as? Date, isFolder: value(kMDItemContentType) as? String == "public.folder")
        }
    }

    /// Every word has to begin a word of the name. nil when nothing is left to look for.
    static func filter(_ words: [String], opened: Bool) -> String? {
        let words = words.map { $0.filter { !"\"\\*?'".contains($0) } }.filter { !$0.isEmpty }
        guard !words.isEmpty else { return nil }
        let names = words.map { "kMDItemFSName == \"\($0)*\"cdw" }
        return (names + (opened ? ["kMDItemLastUsedDate == \"*\""] : [])).joined(separator: " && ")
    }

    /// Leaves out apps, which have their own group, and folders that programs fill.
    static func isWanted(_ path: String) -> Bool {
        guard !path.hasSuffix(".app") else { return false }
        guard !path.contains("/go/pkg/") else { return false }
        return !path.split(separator: "/").contains { $0.hasPrefix(".") || filled.contains(String($0)) || $0.hasSuffix(".app") }
    }

    private static let filled: Set<String> = ["Library", "node_modules", "bower_components", "site-packages", "__pycache__", "DerivedData", "Caches"]
}
