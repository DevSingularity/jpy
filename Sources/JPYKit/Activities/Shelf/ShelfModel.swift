import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class ShelfModel: ActivityModel {
    /// Short feedback in the header.
    enum Notice: Equatable {
        case copiedPath, zipFailed, nothingToPaste, savedPictures, pictureFailed
        case missed(Int)

        var text: String {
            switch self {
            case .copiedPath: "Copied"
            case .zipFailed: "Could not zip"
            case .nothingToPaste: "Nothing to paste"
            case .savedPictures: "Saved in Pictures, jpy"
            case .pictureFailed: "Could not make the picture"
            case .missed(let count): count == 1 ? "1 file did not arrive" : "\(count) files did not arrive"
            }
        }

        var isProblem: Bool {
            switch self {
            case .copiedPath, .nothingToPaste, .savedPictures: false
            case .zipFailed, .pictureFailed, .missed: true
            }
        }
    }

    let preferences: Preferences
    private(set) var items: [ShelfItem] = []
    private(set) var missing: Set<UUID> = []
    private(set) var selection: Set<UUID> = []
    private(set) var thumbnails: [UUID: ShelfThumbnail] = [:]
    private(set) var saveFailed = false
    /// The shelf as it was before the last removal, until something is added or the view goes away.
    private(set) var undoable: [ShelfItem]?
    /// Files on their way: promised by another app, or being zipped.
    private(set) var arriving = 0
    private(set) var notice: Notice?
    /// Where a drag is over the tile. nil without one.
    private(set) var dropZone: ShelfDropZone?
    /// The file Quick Look is showing.
    var preview: URL?
    /// Set by the notch. true when a drag starts in any app, false when it ends.
    var onDrag: ((Bool) -> Void)? { didSet { syncDragWatcher() } }

    @ObservationIgnored private(set) lazy var actions = ShelfActions(model: self)
    /// nil keeps everything in memory.
    @ObservationIgnored private var store: ShelfStore?
    /// Where new pictures go.
    @ObservationIgnored private let pictures: URL
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    @ObservationIgnored private var dragWatcher: ShelfDragWatcher?
    @ObservationIgnored private var watch: ChoiceWatch<ShelfOptions>?
    /// Folders still being written, or read by the app something was dragged to.
    @ObservationIgnored private var busySlots: Set<String> = []
    /// The half and full views overlap for a moment when one replaces the other.
    @ObservationIgnored private var visibleViews = 0

    init(store: ShelfStore? = .standard, preferences: Preferences? = nil, inbox: NotificationCenter = .default, pictures: URL = ShelfPicture.folder) {
        self.pictures = pictures
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.store = store
        inbox.addObserver(forName: ShelfInbox.name, object: nil, queue: .main) { [weak self] note in
            guard let file = ShelfInbox.read(note) else { return }
            MainActor.assumeIsolated { self?.receive(file.data, named: file.name) }
        }
        watch = ChoiceWatch { [preferences = self.preferences] in preferences.values.shelfOptions } onChange: { [weak self] _ in
            self?.removeExpired()
            self?.syncDragWatcher()
        }
    }

    var compact: CompactItem? { nil }
    var options: ShelfOptions { preferences.values.shelfOptions }

    // MARK: Lifecycle

    func start() {
        isStarted = true
        loadIfNeeded()
        removeExpired()
        sweep()
        syncDragWatcher()
    }

    func stop() {
        setVisible(false)
        isStarted = false
        syncDragWatcher()
    }

    /// A drop can come before the shelf was ever shown. Saving without loading first would lose what was there.
    private func loadIfNeeded() {
        guard !isLoaded, !isDemo else { return }
        isLoaded = true
        let now = Date.now
        // Older shelves have no dates. Their time starts now, so nothing vanishes the day the option is turned on.
        items = (store?.load() ?? []).map { ShelfItem(id: $0.id, content: $0.content, added: $0.added ?? now) }
    }

    func setVisible(_ visible: Bool) {
        visibleViews = max(0, visibleViews + (visible ? 1 : -1))
        if visible {
            loadIfNeeded()
            removeExpired()
            lookup?.cancel()
            lookup = Task { await locateFiles() }
        } else if visibleViews == 0 {
            lookup?.cancel()
            selection = []
            undoable = nil
            dropZone = nil
            sweep()
            actions.viewDisappeared()
        }
    }

    func loadDemo() {
        isDemo = true
        store = nil
        (items, thumbnails, missing) = ShelfDemo.content()
    }

    private func syncDragWatcher() {
        guard isStarted, !isDemo, options.opensOnDrag, let onDrag else {
            dragWatcher?.stop()
            dragWatcher = nil
            return
        }
        guard dragWatcher == nil else { return }
        dragWatcher = ShelfDragWatcher(onDrag: onDrag)
        dragWatcher?.start()
    }

    // MARK: Contents

    /// Returns false when nothing on the pasteboard can be used.
    func accept(_ pasteboard: NSPasteboard) -> Bool { accept(pasteboard, in: .keep) }

    func accept(_ pasteboard: NSPasteboard, in zone: ShelfDropZone) -> Bool {
        loadIfNeeded()
        let found = ShelfPasteboard.items(on: pasteboard)
        // Photos adds addresses and text to its promises. The file is what people mean.
        if !found.contains(where: { $0.file != nil }) {
            let promises = PasteboardPromise.all(on: pasteboard)
            if !promises.isEmpty {
                receive(promises, then: zone)
                return true
            }
        }
        guard !found.isEmpty else { return false }
        perform(zone, on: found)
        return true
    }

    private func perform(_ zone: ShelfDropZone, on new: [ShelfItem]) {
        let files = new.compactMap { $0.file?.url }
        switch zone {
        case .keep: add(new)
        case .action(.airDrop): if !actions.airDrop(new) { add(new) }
        case .action(.copyPath):
            actions.copyPaths(of: new)
            show(.copiedPath)
        case .action(.zip): if files.isEmpty { add(new) } else { zip(files) }
        }
    }

    func add(files: [URL]) {
        loadIfNeeded()
        add(files.compactMap { ShelfFile(url: $0).map { ShelfItem(content: .file($0)) } })
    }

    @discardableResult
    private func add(_ new: [ShelfItem]) -> Bool {
        guard !new.isEmpty else { return false }
        undoable = nil
        let now = Date.now
        items = items.adding(new.map { ShelfItem(id: $0.id, content: $0.content, added: now) })
        let added = Set(new.map(\.key))
        missing.subtract(items.filter { added.contains($0.key) }.map(\.id))
        save()
        return true
    }

    /// Takes items off the shelf. Files people own are never touched.
    func remove(_ ids: Set<UUID>) {
        guard items.contains(where: { ids.contains($0.id) }) else { return }
        undoable = items
        items.removeAll { ids.contains($0.id) }
        forgetRemoved()
        save()
    }

    /// Whether what just left includes files that exist nowhere else.
    var undoSavesFiles: Bool {
        let kept = Set(items.map(\.id))
        return (undoable ?? []).contains { !kept.contains($0.id) && slot(of: $0) != nil }
    }

    func clear() { remove(Set(items.map(\.id))) }

    func undoRemove() {
        guard let undoable else { return }
        items = undoable
        self.undoable = nil
        save()
        lookup = Task { await locateFiles() }
    }

    func removeExpired() {
        let expired = items.expired(afterDays: options.clearsAfterDays, now: .now)
        if !expired.isEmpty, !isDemo { remove(expired) }
    }

    /// Another app may still be reading what was dropped on it, so jpy's own copies wait before they go.
    func draggedOut(_ ids: Set<UUID>) {
        guard !options.keepsAfterDragOut else { return }
        let lent = Set(items.filter { ids.contains($0.id) }.compactMap(slot))
        busySlots.formUnion(lent)
        remove(ids)
        guard !lent.isEmpty else { return }
        Task {
            try? await Task.sleep(for: .seconds(600))
            busySlots.subtract(lent)
            sweep()
        }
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

    // MARK: Files of our own

    private func slot(of item: ShelfItem) -> String? {
        item.file.flatMap { store?.received.slot(of: $0.path) }
    }

    /// Deletes received files that left the shelf for good.
    private func sweep() {
        // A failed save leaves the old list on disk, and it still names these files.
        guard let store, isLoaded, !saveFailed, !store.mayReferToMore else { return }
        store.received.sweep(keeping: Set((items + (undoable ?? [])).compactMap(slot)).union(busySlots))
    }

    /// Runs `work` with a fresh folder that stays safe from clearing up until `finish` is called.
    private func withSlot(_ work: (_ slot: URL, _ finish: @escaping @MainActor () -> Void) -> Void) -> Bool {
        guard let store, let slot = try? store.received.makeSlot() else { return false }
        let name = slot.lastPathComponent
        busySlots.insert(name)
        work(slot) { [weak self] in self?.busySlots.remove(name) }
        return true
    }

    func receive(_ promises: [any ShelfPromise], then zone: ShelfDropZone = .keep) {
        loadIfNeeded()
        for promise in promises {
            arriving += 1
            let isReady = withSlot { slot, finish in
                promise.deliver(to: slot) { result in
                    Task { @MainActor in
                        self.delivered(result, then: zone)
                        finish()
                    }
                }
            }
            if !isReady { delivered(.failure(CocoaError(.fileWriteUnknown)), then: zone) }
        }
    }

    private func delivered(_ result: Result<URL, any Error>, then zone: ShelfDropZone) {
        arriving = max(0, arriving - 1)
        guard case .success(let url) = result, let file = ShelfFile(url: url) else {
            if case .missed(let count) = notice { show(.missed(count + 1)) } else { show(.missed(1)) }
            return
        }
        let item = ShelfItem(content: .file(file))
        // It exists only here, so it stays on the shelf whatever else happens to it.
        add([item])
        if zone != .keep { perform(zone, on: [item]) }
    }

    /// A finished file from another component, such as a picture from Mirror.
    func receive(_ data: Data, named name: String) {
        guard !isDemo else { return }
        loadIfNeeded()
        let isReady = withSlot { slot, finish in
            let file = slot.appending(path: name)
            if (try? data.write(to: file)) != nil { add(files: [file]) } else { show(.missed(1)) }
            finish()
        }
        if !isReady { show(.missed(1)) }
    }

    func zip(_ files: [URL]) {
        guard !files.isEmpty else { return }
        arriving += 1
        let isReady = withSlot { slot, finish in
            Task {
                let archive = await Task.detached(priority: .userInitiated) { try? ShelfZip.archive(files, into: slot) }.value
                arriving = max(0, arriving - 1)
                if let archive { add(files: [archive]) } else { show(.zipFailed) }
                finish()
            }
        }
        if !isReady {
            arriving -= 1
            show(.zipFailed)
        }
    }

    // MARK: Pasting and pictures

    func paste(from pasteboard: NSPasteboard) {
        guard !isDemo else { return }
        guard let picture = ShelfPasteboard.picture(on: pasteboard) else {
            if !accept(pasteboard) { show(.nothingToPaste) }
            return
        }
        let name = "Pasted picture \(Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)", timeZone: .current, calendar: .init(identifier: .gregorian))))"
        makePictures { [try ShelfPicture.write(picture, named: name, type: "png", in: $0)] }
    }

    func makePictures(_ kind: ShelfPicture.Kind, from files: [URL]) {
        makePictures { folder in try files.map { try ShelfPicture.make(kind, from: $0, in: folder) } }
    }

    private func makePictures(_ make: @escaping @Sendable (URL) throws -> [URL]) {
        guard !isDemo else { return }
        loadIfNeeded()
        arriving += 1
        let folder = pictures
        Task {
            let made = await Task.detached(priority: .userInitiated) { try? make(folder) }.value
            arriving = max(0, arriving - 1)
            guard let made else { return show(.pictureFailed) }
            add(files: made)
            show(.savedPictures)
        }
    }

    // MARK: Feedback

    func dragMoved(to zone: ShelfDropZone?) { if dropZone != zone { dropZone = zone } }

    func show(_ notice: Notice) {
        self.notice = notice
        noticeTimer?.cancel()
        noticeTimer = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self.notice = nil }
        }
    }

    // MARK: Looking files up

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
            return ShelfItem(id: item.id, content: .file(file), added: item.added)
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
    /// What the handle in the header carries: the selection, or everything.
    var carried: [ShelfItem] { selection.isEmpty ? usable : usableSelection }
    func selectAll() { selection = Set(items.map(\.id)) }
    func toggleAll() { selection.count == items.count ? selectNone() : selectAll() }
    func selectNone() { selection = [] }

    /// The one selected item. nil when there are none or several.
    var selected: ShelfItem? { selection.count == 1 ? items.first { selection.contains($0.id) } : nil }

    func selectNext(by key: KeyEquivalent, columns: Int, isRightToLeft: Bool = false) {
        guard let first = items.first else { return }
        guard let index = items.lastIndex(where: { selection.contains($0.id) }) else { return select(first.id) }
        let next = ArrowStep.index(from: index, by: key, count: items.count, columns: columns, isRightToLeft: isRightToLeft)
        next.map { select(items[$0].id) }
    }
}
