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

        var item: ClipboardItem? { if case .item(let item, _) = self { item } else { nil } }
    }

    /// What stands beside or over the list. All but the first belong to `subject`.
    enum Pane: Equatable { case preview, actions, forms, edit, name, snippet }

    private static let pageSize = 150

    var query = "" { didSet { if query != oldValue { showPreview(); search(keepsSelection: false) } } }
    var filter = ClipboardFilter.all { didSet { if filter != oldValue { showPreview(); search(keepsSelection: false) } } }
    var results: [ClipboardItem] { found.items }
    /// Not Equatable, or every change would compare ten thousand copies.
    private struct Found: Sendable {
        var items: [ClipboardItem] = []
        /// Nothing had the words as they were typed.
        var isClose = false
    }
    private var found = Found()
    /// The part of the results on screen. Grows as the list is scrolled.
    private(set) var rows: [Row] = []
    /// The rows, then old ones up to a screenful, which are drawn but not seen. A longer list then fills them instead of making new ones, which takes longer than a frame.
    private(set) var slots: [Row] = []
    private static let screenful = 7
    private(set) var index = 0
    /// Copies to use or delete together. Empty until a second one is chosen, or the first one with Command D.
    private(set) var chosenIDs: Set<String> = []
    /// Chosen one by one. They stay chosen while the arrows move on and while something else is looked for.
    private(set) var isMarking = false
    /// Where a range started.
    @ObservationIgnored private var anchor: String?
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
    /// Each kind in the order it has before a search, made once per change of the history.
    @ObservationIgnored private var ordered: [ClipboardFilter: [ClipboardItem]] = [:]
    /// A search on its way. The last answer stays until it is there.
    @ObservationIgnored private var search: (rank: @Sendable () -> Found, keepsSelection: Bool, task: Task<Void, Never>)?

    /// In the order they were copied, which is how they are pasted.
    var chosen: [ClipboardItem] { chosenIDs.isEmpty ? [] : (isMarking ? items : results).filter { chosenIDs.contains($0.id) }.sorted { $0.date < $1.date } }

    var isTyping: Bool { [.edit, .name, .snippet].contains(pane) }
    var selected: ClipboardItem? { results.indices.contains(index) ? results[index] : nil }

    func update(_ items: [ClipboardItem], groups: [ClipboardGroup] = []) {
        self.items = items
        self.groups = groups
        ordered = [:]
        if isMarking { keepChosen(among: items) }
        search(keepsSelection: true)
        if items.isEmpty { slots = [] }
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
        // Nothing that was deleted may stay behind.
        slots = rows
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

    func move(by offset: Int) { isMarking ? highlight(at: index + offset) : select(at: index + offset) }

    func chooseNone() { (chosenIDs, anchor, isMarking) = ([], nil, false) }

    private func keepChosen(among items: [ClipboardItem]) {
        if !chosenIDs.isEmpty { chosenIDs.formIntersection(items.map(\.id)) }
        if chosenIDs.count < (isMarking ? 1 : 2) { chooseNone() }
    }

    /// Adds the highlighted copy or takes it out again.
    func mark() {
        guard let id = selected?.id else { return }
        isMarking = true
        if chosenIDs.remove(id) == nil { chosenIDs.insert(id) }
        anchor = id
        if chosenIDs.isEmpty { chooseNone() }
    }

    /// Everything from where it started up to here.
    func choose(to position: Int) {
        guard let start = anchor ?? selected?.id, let first = results.firstIndex(where: { $0.id == start }) else { return }
        let marked = isMarking ? chosenIDs : []
        highlight(at: position)
        chosenIDs = first == index && marked.isEmpty ? [] : marked.union(results[min(first, index)...max(first, index)].map(\.id))
        anchor = start
    }

    /// Adds one or takes it out again.
    func toggle(at position: Int) {
        guard results.indices.contains(position) else { return }
        var ids = chosenIDs
        if ids.isEmpty, let selected { ids.insert(selected.id) }
        let id = results[position].id
        if ids.remove(id) == nil { ids.insert(id) }
        // At least one stays chosen.
        guard let rest = ids.contains(id) ? id : results.first(where: { ids.contains($0.id) })?.id else { return }
        select(at: results.firstIndex { $0.id == rest } ?? position)
        (chosenIDs, anchor) = (ids.count > 1 ? ids : [], rest)
    }

    func select(at position: Int) {
        chooseNone()
        highlight(at: position)
    }

    private func highlight(at position: Int) {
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
        rows = Self.rows(for: Array(results.prefix(limit)), groups: groups, isSearching: !query.isEmpty, isClose: found.isClose, now: .now)
        slots = rows
    }

    private func search(keepsSelection: Bool) {
        let keepsSelection = keepsSelection && search?.keepsSelection != false
        search?.task.cancel()
        search = nil
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return show(Found(items: inOrder()), isSearching: false, keepsSelection) }
        let rank = { @Sendable [query, filter, items, groups] in
            let items = filter.kind.map { kind in items.filter { $0.kind == kind } } ?? items
            let found = ClipboardRanking.matches(query, in: items, groups: groups)
            guard found.isEmpty else { return Found(items: found) }
            let close = ClipboardRanking.close(to: query, in: items)
            return Found(items: close, isClose: !close.isEmpty)
        }
        search = (rank, keepsSelection, Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated, operation: rank).value
            guard let self, !Task.isCancelled else { return }
            search = nil
            show(found, isSearching: true, keepsSelection)
        })
    }

    /// For a key that acts on the results, so Return never uses the answer to fewer letters.
    func finish() {
        guard let search else { return }
        search.task.cancel()
        self.search = nil
        show(search.rank(), isSearching: true, search.keepsSelection)
    }

    func settled() async { await search?.task.value }

    private func inOrder() -> [ClipboardItem] {
        if let known = ordered[filter] { return known }
        let wanted = filter.kind.map { kind in items.filter { $0.kind == kind } } ?? items
        let result = wanted.contains(where: \.isPinned) ? ClipboardSection.pinned(wanted, groups: groups).flatMap(\.items) + wanted.filter { !$0.isPinned } : wanted
        ordered[filter] = result
        return result
    }

    private func show(_ found: Found, isSearching: Bool, _ keepsSelection: Bool) {
        let previous = keepsSelection ? selected?.id : nil, items = found.items
        self.found = found
        if !isMarking { keepsSelection ? keepChosen(among: items) : chooseNone() }
        index = previous.flatMap { id in items.firstIndex { $0.id == id } } ?? (keepsSelection ? min(index, max(items.count - 1, 0)) : 0)
        limit = max(Self.pageSize, index + Self.pageSize / 2)
        rows = Self.rows(for: Array(items.prefix(limit)), groups: groups, isSearching: isSearching, isClose: found.isClose, now: .now)
        slots = rows + slots.prefix(Self.screenful).dropFirst(rows.count)
    }

    nonisolated static func rows(for items: [ClipboardItem], groups: [ClipboardGroup] = [], isSearching: Bool, isClose: Bool = false, now: Date, calendar: Calendar = .current) -> [Row] {
        var rows: [Row] = isClose ? [.header("Close to what you typed", id: "close")] : [], last: String?
        let days = days(before: now, calendar)
        for (index, item) in items.enumerated() {
            if !isSearching {
                let group = item.isPinned ? groups.first { $0.id == item.group } : nil
                let title = group?.title ?? (item.isPinned ? "Pinned" : (days.first { item.place >= $0.start }?.title ?? "Older"))
                let id = group?.id.uuidString ?? title
                if id != last { rows.append(.header(title, id: id)) }
                last = id
            }
            rows.append(.item(item, index: index))
        }
        return rows
    }

    private nonisolated static func days(before now: Date, _ calendar: Calendar) -> [(title: String, start: Date)] {
        let today = calendar.startOfDay(for: now)
        return [("Today", 0), ("Yesterday", 1), ("Last 7 days", 6), ("Last 30 days", 29)].map { ($0.0, calendar.date(byAdding: .day, value: -$0.1, to: today) ?? today) }
    }
}
