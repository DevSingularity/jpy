import AppKit
import Observation

@MainActor @Observable
final class ShelfModel: ActivityModel {
    let preferences: Preferences
    private(set) var items: [ShelfItem] = []
    private(set) var missing: Set<UUID> = []
    private(set) var selection: Set<UUID> = []
    private(set) var thumbnails: [UUID: ShelfThumbnail] = [:]
    private(set) var saveFailed = false
    /// The shelf as it was before the last removal, until something is added or the view goes away.
    private(set) var undoable: [ShelfItem]?
    /// The file Quick Look is showing.
    var preview: URL?

    @ObservationIgnored private(set) lazy var actions = ShelfActions(model: self)
    /// nil keeps everything in memory.
    @ObservationIgnored private var store: ShelfStore?
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var lookup: Task<Void, Never>?

    /// The half and full views overlap for a moment when one replaces the other.
    @ObservationIgnored private var visibleViews = 0

    init(store: ShelfStore? = .standard, preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.store = store
    }

    var compact: CompactItem? { nil }

    func start() { items = store?.load() ?? [] }

    func setVisible(_ visible: Bool) {
        visibleViews = max(0, visibleViews + (visible ? 1 : -1))
        if visible {
            lookup?.cancel()
            lookup = Task { await locateFiles() }
        } else if visibleViews == 0 {
            lookup?.cancel()
            selection = []
            undoable = nil
            actions.viewDisappeared()
        }
    }

    func loadDemo() {
        isDemo = true
        store = nil
        (items, thumbnails, missing) = ShelfDemo.content()
    }

    // MARK: Contents

    /// Returns false when nothing on the pasteboard can be kept.
    func accept(_ pasteboard: NSPasteboard) -> Bool {
        add(ShelfPasteboard.items(on: pasteboard))
    }

    func add(files: [URL]) {
        _ = add(files.compactMap { ShelfFile(url: $0).map { ShelfItem(content: .file($0)) } })
    }

    private func add(_ new: [ShelfItem]) -> Bool {
        guard !new.isEmpty else { return false }
        undoable = nil
        items = items.adding(new)
        let added = Set(new.map(\.key))
        missing.subtract(items.filter { added.contains($0.key) }.map(\.id))
        save()
        return true
    }

    /// Takes items off the shelf. The files themselves are never touched.
    func remove(_ ids: Set<UUID>) {
        guard items.contains(where: { ids.contains($0.id) }) else { return }
        undoable = items
        items.removeAll { ids.contains($0.id) }
        forgetRemoved()
        save()
    }

    func clear() { remove(Set(items.map(\.id))) }

    func undoRemove() {
        guard let undoable else { return }
        items = undoable
        self.undoable = nil
        save()
        lookup = Task { await locateFiles() }
    }

    private func forgetRemoved() {
        let kept = Set(items.map(\.id))
        missing.formIntersection(kept)
        selection.formIntersection(kept)
        thumbnails = thumbnails.filter { kept.contains($0.key) }
    }

    private func save() {
        guard let store else { return }
        do {
            try store.save(items)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }

    // MARK: Files

    /// Follows moved files and marks the ones that are gone. Disks can be slow, so this runs off the main thread.
    func locateFiles() async {
        guard !isDemo else { return }
        let files = items.compactMap { item in item.file.map { (id: item.id, file: $0) } }
        guard !files.isEmpty else { return }
        let results = await Task.detached { files.map { ($0.id, $0.file.located()) } }.value
        guard !Task.isCancelled else { return }

        let located = Dictionary(uniqueKeysWithValues: results)
        let updated = items.map { item in
            guard let file = located[item.id] ?? nil else { return item }
            return ShelfItem(id: item.id, content: .file(file))
        }.withoutDuplicates()
        missing = Set(located.filter { $0.value == nil }.keys)
        guard updated != items else { return }
        items = updated
        forgetRemoved()
        save()
    }

    func loadThumbnail(for item: ShelfItem) async {
        guard !isDemo, let file = item.file, !missing.contains(item.id) else { return }
        guard let thumbnail = await ShelfThumbnail.make(for: file.url), !Task.isCancelled,
              items.contains(where: { $0.id == item.id }) else { return }
        thumbnails[item.id] = thumbnail
    }

    // MARK: Selection

    /// Selected items in shelf order, without files that are gone.
    var usableSelection: [ShelfItem] { usable.filter { selection.contains($0.id) } }
    var usable: [ShelfItem] { items.filter { !missing.contains($0.id) } }

    func select(_ id: UUID) { selection = [id] }
    func toggle(_ id: UUID) { selection.formSymmetricDifference([id]) }
    func selectAll() { selection = Set(items.map(\.id)) }
    func selectNone() { selection = [] }
}
