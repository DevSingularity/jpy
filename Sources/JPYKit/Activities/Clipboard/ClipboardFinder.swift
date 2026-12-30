import Foundation
import Observation

enum ClipboardFilter: CaseIterable, Hashable {
    case all, text, links, images, files, colors

    var title: String {
        switch self {
        case .all: "All"
        case .text: "Text"
        case .links: "Links"
        case .images: "Images"
        case .files: "Files"
        case .colors: "Colours"
        }
    }

    var kind: ClipboardItem.Kind? {
        switch self {
        case .all: nil
        case .text: .text
        case .links: .link
        case .images: .image
        case .files: .file
        case .colors: .color
        }
    }
}

/// What the browser shows: query, filter, results and selection.
@MainActor @Observable
final class ClipboardFinder {
    enum Row: Identifiable, Equatable {
        case header(String, id: String)
        case item(ClipboardItem, index: Int)

        var id: String {
            switch self {
            case .header(_, let id): "header " + id
            case .item(let item, _): item.id
            }
        }
    }

    /// What stands beside or over the list. All but the first belong to `subject`.
    enum Pane: Equatable { case preview, actions, edit, name, snippet }

    private static let pageSize = 150

    var query = "" { didSet { if query != oldValue { showPreview(); search(keepsSelection: false) } } }
    var filter = ClipboardFilter.all { didSet { if filter != oldValue { search(keepsSelection: false) } } }
    private(set) var results: [ClipboardItem] = []
    /// The part of the results on screen. Grows as the list is scrolled.
    private(set) var rows: [Row] = []
    private(set) var index = 0
    private(set) var pane = Pane.preview
    /// The copy being changed. It stays the same when new copies arrive.
    private(set) var subject: ClipboardItem?
    /// The text or name being typed.
    var draft = ""
    private(set) var original = ""
    var actionIndex = 0

    @ObservationIgnored private var items: [ClipboardItem] = []
    @ObservationIgnored private var groups: [ClipboardGroup] = []
    @ObservationIgnored private var limit = pageSize

    var isTyping: Bool { [.edit, .name, .snippet].contains(pane) }
    var selected: ClipboardItem? { results.indices.contains(index) ? results[index] : nil }

    func update(_ items: [ClipboardItem], groups: [ClipboardGroup] = []) {
        self.items = items
        self.groups = groups
        search(keepsSelection: true)
    }

    func show(_ pane: Pane, for item: ClipboardItem, draft: String = "") {
        (self.pane, subject, self.draft, original, actionIndex) = (pane, item, draft, draft, 0)
    }

    func showPreview() {
        guard pane != .preview else { return }
        (pane, subject, draft, original) = (.preview, nil, "", "")
    }

    func reset() {
        showPreview()
        query = ""
        filter = .all
        search(keepsSelection: false)
        // Opening and pressing Return uses the newest copy, even with pins above it.
        select(at: results.firstIndex { !$0.isPinned } ?? 0)
    }

    /// Goes back one step. Returns false when there was none left and the panel should close.
    func escape() -> Bool {
        guard pane == .preview else {
            showPreview()
            return true
        }
        guard !query.isEmpty else { return false }
        query = ""
        return true
    }

    func move(by offset: Int) { select(at: index + offset) }

    func select(at position: Int) {
        guard !results.isEmpty else { return }
        index = min(max(position, 0), results.count - 1)
        if index >= limit - 1 { showMore() }
    }

    func stepFilter(by offset: Int) {
        let all = ClipboardFilter.allCases
        let next = (all.firstIndex(of: filter)! + offset + all.count) % all.count
        filter = all[next]
    }

    func showMore() {
        guard limit < results.count else { return }
        limit += Self.pageSize
        rows = Self.rows(for: Array(results.prefix(limit)), groups: groups, isSearching: !query.isEmpty, now: .now)
    }

    private func search(keepsSelection: Bool) {
        let previous = keepsSelection ? selected?.id : nil
        let wanted = filter.kind.map { kind in items.filter { $0.kind == kind } } ?? items
        let isSearching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        results = isSearching ? ClipboardRanking.matches(query, in: wanted, groups: groups)
            : ClipboardSection.pinned(wanted, groups: groups).flatMap(\.items) + wanted.filter { !$0.isPinned }
        index = previous.flatMap { id in results.firstIndex { $0.id == id } } ?? (keepsSelection ? min(index, max(results.count - 1, 0)) : 0)
        limit = max(Self.pageSize, index + Self.pageSize / 2)
        rows = Self.rows(for: Array(results.prefix(limit)), groups: groups, isSearching: isSearching, now: .now)
    }

    nonisolated static func rows(for items: [ClipboardItem], groups: [ClipboardGroup] = [], isSearching: Bool, now: Date, calendar: Calendar = .current) -> [Row] {
        var rows: [Row] = [], last: String?
        for (index, item) in items.enumerated() {
            if !isSearching {
                let group = item.isPinned ? groups.first { $0.id == item.group } : nil
                let title = group?.title ?? (item.isPinned ? "Pinned" : day(of: item.place, now: now, calendar: calendar))
                let id = group?.id.uuidString ?? title
                if id != last { rows.append(.header(title, id: id)) }
                last = id
            }
            rows.append(.item(item, index: index))
        }
        return rows
    }

    private nonisolated static func day(of date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        return switch days {
        case ...0: "Today"
        case 1: "Yesterday"
        case ..<7: "Last 7 days"
        case ..<30: "Last 30 days"
        default: "Older"
        }
    }
}
