import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class ShelfModel: ActivityModel {
    /// Short feedback in the header.
    enum Notice: Equatable {
        case copiedPath, zipFailed, nothingToPaste, saved, pictureFailed, animated, tooLarge
        case missed(Int)
        case smaller(ShelfSmallerQueue.Outcome)

        var text: String {
            switch self {
            case .copiedPath: "Copied"
            case .zipFailed: "Could not zip"
            case .nothingToPaste: "Nothing to paste"
            case .saved: "Saved in Pictures, jpy"
            case .pictureFailed: "Could not make the picture"
            case .animated: "Animations stay as they are"
            case .tooLarge: "Too large to change"
            case .missed(let count): count == 1 ? "1 file did not arrive" : "\(count) files did not arrive"
            case .smaller(let outcome): outcome.text
            }
        }

        var isProblem: Bool {
            switch self {
            case .copiedPath, .nothingToPaste, .saved, .animated: false
            case .zipFailed, .pictureFailed, .tooLarge, .missed: true
            case .smaller(let outcome): outcome.isProblem
            }
        }

        /// Which files, and why.
        var details: String { if case .smaller(let outcome) = self { outcome.details } else { text } }
        /// It comes long after the click, when the shelf may be closed.
        var waitsToBeSeen: Bool { if case .smaller = self { true } else { false } }
    }

    let preferences: Preferences
    let downloads: Downloads
    let smaller: ShelfSmallerQueue
    private(set) var items: [ShelfItem] = []
    private(set) var missing: Set<UUID> = []
    private(set) var selection: Set<UUID> = []
    private(set) var thumbnails: [UUID: ShelfThumbnail] = [:]
    private(set) var saveFailed = false
    /// The shelf as it was before each removal, oldest first, until the view goes away.
    private var removals: [[ShelfItem]] = []
    var undoable: [ShelfItem]? { removals.last }
    /// Files on their way: promised by another app, or being zipped.
    private(set) var arriving = 0
    private(set) var notice: Notice?
    /// Where a drag is over the tile. nil without one.
    private(set) var dropZone: ShelfDropZone?
    /// The file Quick Look is showing.
    var preview: URL?
    /// Counts what was dropped, so a window that opened for a drag knows whether to stay.
    private(set) var drops = 0
    /// Set by the notch. Drags in other apps that ask for the shelf.
    var onDrag: ((ShelfDrag) -> Void)? { didSet { syncDragWatcher() } }

    @ObservationIgnored private(set) lazy var actions = ShelfActions(model: self)
    /// nil keeps everything in memory.
    @ObservationIgnored var clock = ClockCheck()
    @ObservationIgnored private var store: ShelfStore?
    /// Where new pictures and zips go.
    @ObservationIgnored private let madeFolder: URL
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    @ObservationIgnored private var dragWatcher: ShelfDragWatcher?
    @ObservationIgnored private var arrivals: ShelfArrivals?
    @ObservationIgnored private lazy var departures = ShelfDepartures { [weak self] in self?.left($0) }
    @ObservationIgnored private var watch: ChoiceWatch<ShelfOptions>?
    /// Folders still being written, or read by the app something was dragged to.
    @ObservationIgnored private var busySlots: Set<String> = []
    /// Of our own files, those the person took off and those that never became whole. Nothing else is ever deleted.
    @ObservationIgnored private var discarded: Set<ShelfFolder.Place> = []
    /// The half and full views overlap for a moment when one replaces the other.
    @ObservationIgnored private var visibleViews = 0

    init(store: ShelfStore? = .standard, preferences: Preferences? = nil, inbox: NotificationCenter = .default, made: URL = ShelfMade.folder, downloads: Downloads? = nil, smaller: ShelfSmallerQueue? = nil) {
        madeFolder = made
        self.smaller = smaller ?? ShelfSmallerQueue(made: made)
        self.downloads = downloads ?? Downloads()
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.store = store
        inbox.addObserver(forName: ShelfInbox.name, object: nil, queue: .main) { [weak self] note in
            guard let file = ShelfInbox.read(note) else { return }
            MainActor.assumeIsolated { self?.receive(file.data, named: file.name) }
        }
        // A disk that was full may have room by now.
        inbox.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.saveFailed == true { self?.save() } }
        }
        watch = ChoiceWatch { [preferences = self.preferences] in preferences.values.shelfOptions } onChange: { [weak self] _ in
            self?.removeExpired()
            self?.syncDragWatcher()
            self?.syncDownloads()
        }
        self.downloads.onArrival = { [weak self] in self?.addDownload($0) }
        self.smaller.onMade = { [weak self] in self?.add(files: [$0]) }
        self.smaller.onEnd = { [weak self] in self?.show(.smaller($0)) }
    }

    /// What the person asked for and waits for comes before a download, which has its ring again right after.
    var compact: CompactItem? { smaller.compact ?? downloads.compact }
    var options: ShelfOptions { preferences.values.shelfOptions }

    // MARK: Lifecycle

    func start() {
        isStarted = true
        loadIfNeeded()
        removeExpired()
        sweep()
        syncDragWatcher()
        syncDownloads()
    }

    func stop() {
        setVisible(false)
        isStarted = false
        departures.stop()
        smaller.stop()
        syncDragWatcher()
        syncDownloads()
    }

    /// A drop can come before the shelf was ever shown. Saving without loading first would lose what was there.
    private func loadIfNeeded() {
        guard !isLoaded, !isDemo else { return }
        isLoaded = true
        let now = Date.now
        // Older shelves have no dates. Their time starts now, so nothing vanishes the day the option is turned on.
        items = (store?.load() ?? []).map { item in
            var item = item
            item.added = item.added ?? now
            return item
        }
        guard let received = store?.received else { return }
        let found = received.unlisted(besides: places(items))
        discarded = found.leftover
        // The list was lost, or could not be saved. Such a file may be the only copy.
        add(files: found.lost.map(received.url(of:)).sorted { $0.path < $1.path })
    }

    func setVisible(_ visible: Bool) {
        visibleViews = max(0, visibleViews + (visible ? 1 : -1))
        if visible {
            loadIfNeeded()
            removeExpired()
            downloads.lookAgain()
            if let notice, notice.waitsToBeSeen { show(notice) }
            lookup?.cancel()
            lookup = Task { await locateFiles() }
        } else if visibleViews == 0 {
            lookup?.cancel()
            selection = []
            removals = []
            dropZone = nil
            if saveFailed { save() }
            sweep()
            actions.viewDisappeared()
        }
    }

    func loadDemo() {
        isDemo = true
        store = nil
        (items, thumbnails, missing) = ShelfDemo.content()
    }

    /// Before anything was put here.
    func loadEmptyDemo() {
        loadDemo()
        (items, thumbnails, missing) = ([], [:], [])
    }

    private func syncDragWatcher() {
        guard isStarted, !isDemo, options.opensOnDrag != .never, let onDrag else {
            dragWatcher?.stop()
            dragWatcher = nil
            return
        }
        guard dragWatcher?.opening != options.opensOnDrag else { return }
        dragWatcher?.stop()
        dragWatcher = ShelfDragWatcher(opening: options.opensOnDrag, onDrag: onDrag)
        dragWatcher?.start()
    }

    private func syncDownloads() {
        guard !isDemo else { return }
        isStarted && options.showsDownloads ? downloads.start() : downloads.stop()
        if isStarted, !options.showsDownloads { drop(Set(items.filter { $0.isDownload == true }.map(\.id))) }
    }

    // MARK: Contents

    /// Returns false when nothing on the pasteboard can be used.
    func accept(_ pasteboard: NSPasteboard, in zone: ShelfDropZone = .keep) -> Bool {
        loadIfNeeded()
        let found = ShelfPasteboard.items(on: pasteboard)
        // Photos adds addresses and text to its promises. The file is what people mean.
        if !found.contains(where: { $0.file != nil }) {
            let promises = PasteboardPromise.all(on: pasteboard)
            if !promises.isEmpty {
                receive(promises, then: zone)
                drops += 1
                return true
            }
        }
        guard !found.isEmpty else { return false }
        perform(zone, on: found)
        drops += 1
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

    private func add(_ new: [ShelfItem]) {
        guard !new.isEmpty else { return }
        let now = Date.now
        items = items.adding(new.map { item in
            var item = item
            item.added = now
            return item
        })
        let added = Set(new.map(\.key))
        missing.subtract(items.filter { added.contains($0.key) }.map(\.id))
        save()
    }

    /// What somebody put here on purpose stays theirs.
    private func addDownload(_ url: URL) {
        loadIfNeeded()
        guard let file = ShelfFile(url: url) else { return }
        let item = ShelfItem(content: .file(file), isDownload: true)
        guard !items.contains(where: { $0.key == item.key && $0.isDownload != true }) else { return }
        add([item])
        drop(items.olderDownloads)
    }

    /// Lets go of references that came by themselves. Nobody removed them, so there is nothing to undo.
    private func drop(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        items.removeAll { ids.contains($0.id) }
        forgetRemoved()
        save()
    }

    /// Takes items off the shelf. Files people own are never touched.
    func remove(_ ids: Set<UUID>) {
        guard items.contains(where: { ids.contains($0.id) }) else { return }
        removals.append(items)
        let removed = items.filter { ids.contains($0.id) }
        items.removeAll { ids.contains($0.id) }
        forgetRemoved()
        discard(places(removed).subtracting(places(items)))
        save()
    }

    /// Whether what just left includes files that exist nowhere else.
    var undoSavesFiles: Bool {
        let kept = Set(items.map(\.id))
        return (undoable ?? []).contains { !kept.contains($0.id) && place(of: $0) != nil }
    }

    func clear() { remove(Set(items.map(\.id))) }

    func undoRemove() {
        guard let undoable = removals.popLast() else { return }
        // What came in since then stays.
        let known = Set(undoable.map(\.id))
        items = (items.filter { !known.contains($0.id) } + undoable).withoutDuplicates()
        save()
        lookup = Task { await locateFiles() }
    }

    func removeExpired() {
        guard clock.isPlausible(.now) else { return }
        let expired = items.expired(afterDays: options.clearsAfterDays, now: .now)
        if !expired.isEmpty, !isDemo { remove(expired) }
    }

    /// What another app may do with a drag. The answer is one for all of it, so a single file that exists only here makes it a copy.
    func operations(for items: [ShelfItem]) -> NSDragOperation {
        guard !options.alwaysCopies, items.contains(where: { $0.file != nil }), items.allSatisfy({ place(of: $0) == nil }) else { return .copy }
        // Generic is what macOS makes of Command.
        return [.copy, .move, .generic]
    }

    /// Finder can still ask about a file with the same name, and Stop keeps the item here. A received file may be the only one,
    /// and Terminal takes just its path, so it always waits for its copy. The rest was taken.
    /// jpy itself never deletes or moves the original, whatever the other app says it did.
    func draggedOut(_ ids: Set<UUID>, operation: NSDragOperation = .copy, asksFirst: Bool, since start: FSEventStreamEventId = ShelfArrivals.now, in folder: String = "/") {
        if operation != .copy { departures.watch(items.filter { ids.contains($0.id) }) }
        guard !options.keepsAfterDragOut else { return }
        let received = Set(items.filter { place(of: $0) != nil }.map(\.id))
        let files = items.filter { ids.contains($0.id) && $0.file != nil && (asksFirst || received.contains($0.id)) }
        taken(ids.subtracting(files.map(\.id)))
        guard !files.isEmpty, operation != .move else { return }
        arrivals?.stop()
        arrivals = ShelfArrivals(of: files, received: received, in: folder, since: start) { [weak self] in self?.taken([$0]) }
    }

    /// The file is no longer where it was. An app that saved over it leaves another one in its place, and nothing has moved.
    private func left(_ id: UUID) {
        guard let file = items.first(where: { $0.id == id })?.file else { return }
        Task {
            let (isThere, found) = await Task.detached { (FileManager.default.fileExists(atPath: file.path), file.located()) }.value
            guard !isThere else { return }
            // On another disk or in the Trash there is nothing to follow.
            if let found, options.keepsAfterDragOut { follow([id: found]) } else { taken([id]) }
        }
    }

    /// Another app may still be reading what was dropped on it, so jpy's own copies wait before they go.
    private func taken(_ ids: Set<UUID>) {
        let lent = Set(items.filter { ids.contains($0.id) }.compactMap { place(of: $0)?.slot })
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
        let back = discarded.intersection(places(items))
        if !back.isEmpty {
            discarded.subtract(back)
            noteDiscarded(in: back)
        }
        do {
            try store.save(items)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }

    // MARK: Files of our own

    private func place(of item: ShelfItem) -> ShelfFolder.Place? { item.file.flatMap { store?.received.place(of: $0.path) } }
    private func places(_ items: [ShelfItem]) -> Set<ShelfFolder.Place> { Set(items.compactMap(place)) }

    private func discard(_ places: Set<ShelfFolder.Place>) {
        discarded.formUnion(places)
        noteDiscarded(in: places)
    }

    /// On disk too, because jpy can quit before Undo is over.
    private func noteDiscarded(in places: Set<ShelfFolder.Place>) {
        for slot in Set(places.map(\.slot)) { store?.received.noteRemoved(discarded.filter { $0.slot == slot }.compactMap(\.name), in: slot) }
    }

    /// Deletes received files that left the shelf for good.
    private func sweep() {
        // A failed save leaves the old list on disk, and it still names these files.
        guard let received = store?.received, isLoaded, !saveFailed else { return }
        let kept = places(items + removals.joined()), slots = Set(kept.map(\.slot))
        let gone = discarded.filter { place in
            guard !busySlots.contains(place.slot) else { return false }
            return place.name == nil ? !slots.contains(place.slot) : !kept.contains(place) && !kept.contains(.init(slot: place.slot))
        }
        guard !gone.isEmpty else { return }
        gone.forEach(received.delete)
        discarded.subtract(gone)
        noteDiscarded(in: gone)
    }

    /// Runs `work` with a fresh folder that stays safe from clearing up until `finish` is called, which says whether any file arrived.
    private func withSlot(_ work: (_ slot: URL, _ finish: @escaping @MainActor (Bool) -> Void) -> Void) -> Bool {
        guard let store, let slot = try? store.received.makeSlot() else { return false }
        let name = slot.lastPathComponent
        busySlots.insert(name)
        work(slot) { [weak self] hasFile in
            self?.busySlots.remove(name)
            if !hasFile { self?.discarded.insert(.init(slot: name)) }
        }
        return true
    }

    func receive(_ promises: [any ShelfPromise], then zone: ShelfDropZone = .keep) {
        loadIfNeeded()
        var left = promises.count, arrived: [ShelfItem] = []
        func delivered(_ result: Result<URL, any Error>) {
            if let item = take(result) { arrived.append(item) }
            left -= 1
            // Together, or three photos would make three zips and leave one path on the clipboard.
            if left == 0, zone != .keep, !arrived.isEmpty { perform(zone, on: arrived) }
        }
        for promise in promises {
            arriving += 1
            let isReady = withSlot { [received = store?.received] slot, finish in
                var remaining = 0, hasFile = false
                remaining = promise.deliver(to: slot) { result in
                    let isWhole = (try? result.get()) != nil
                    // At once, because jpy can quit before the main thread hears of it.
                    if isWhole { received?.arrived(in: slot.lastPathComponent) }
                    Task { @MainActor in
                        hasFile = hasFile || isWhole
                        delivered(result)
                        remaining -= 1
                        if remaining == 0 { finish(hasFile) }
                    }
                }
                arriving += remaining - 1
                left += remaining - 1
            }
            if !isReady { delivered(.failure(CocoaError(.fileWriteUnknown))) }
        }
    }

    /// It exists only here, so it stays on the shelf whatever else happens to it.
    private func take(_ result: Result<URL, any Error>) -> ShelfItem? {
        arriving -= 1
        guard case .success(let url) = result, let file = ShelfFile(url: url) else {
            if case .missed(let count) = notice { show(.missed(count + 1)) } else { show(.missed(1)) }
            return nil
        }
        let item = ShelfItem(content: .file(file))
        add([item])
        return item
    }

    /// A finished file from another component, such as a picture from Mirror.
    func receive(_ data: Data, named name: String) {
        guard !isDemo else { return }
        loadIfNeeded()
        let isReady = withSlot { slot, finish in
            let file = slot.appending(path: name)
            let isWhole = (try? data.write(to: file)) != nil
            if isWhole {
                store?.received.arrived(in: slot.lastPathComponent)
                add(files: [file])
            } else { show(.missed(1)) }
            finish(isWhole)
        }
        if !isReady { show(.missed(1)) }
    }

    // MARK: Zips, pasting and pictures

    func zip(_ files: [URL]) {
        guard !files.isEmpty else { return }
        make { folder in (try? ShelfZip.archive(files, in: folder)).map { ([$0], .saved) } ?? ([], .zipFailed) }
    }

    func paste(from pasteboard: NSPasteboard) {
        guard !isDemo else { return }
        guard let picture = ShelfPasteboard.picture(on: pasteboard) else {
            if !accept(pasteboard) { show(.nothingToPaste) }
            return
        }
        let name = "Pasted picture \(Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)", timeZone: .current, calendar: .init(identifier: .gregorian))))"
        make { folder in (try? ShelfMade.save(picture, named: name, type: "png", in: folder)).map { ([$0], .saved) } ?? ([], .pictureFailed) }
    }

    func makePictures(_ kind: ShelfPicture.Kind, from files: [URL]) {
        // One that cannot be read must not lose the ones that can.
        make { folder in
            files.reduce(into: ([], .saved)) { result, file in
                do { result.0 += try ShelfPicture.make(kind, from: file, in: folder) } catch ShelfPicture.Failure.animated {
                    result.1 = .animated
                } catch ShelfPicture.Failure.tooLarge { result.1 = .tooLarge } catch { result.1 = .pictureFailed }
            }
        }
    }

    func makeSmaller(_ files: [URL], for purpose: ShelfSmaller.Purpose) {
        guard !isDemo else { return }
        loadIfNeeded()
        smaller.add(files, for: purpose)
    }

    private func make(_ make: @escaping @Sendable (URL) -> ([URL], Notice)) {
        guard !isDemo else { return }
        loadIfNeeded()
        arriving += 1
        let folder = madeFolder
        Task {
            let (made, notice) = await Task.detached(priority: .userInitiated) { make(folder) }.value
            arriving = max(0, arriving - 1)
            add(files: made)
            show(notice)
        }
    }

    // MARK: Feedback

    func dragMoved(to zone: ShelfDropZone?) { if dropZone != zone { dropZone = zone } }

    func show(_ notice: Notice) {
        self.notice = notice
        noticeTimer?.cancel()
        guard visibleViews > 0 || !notice.waitsToBeSeen else { return }
        noticeTimer = Task {
            try? await Task.sleep(for: .seconds(notice.waitsToBeSeen ? 8 : 4))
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
        missing = Set(located.filter { $0.value == nil }.keys)
        follow(located.compactMapValues { $0 })
        // A download somebody threw away leaves no hole.
        drop(missing.intersection(items.filter { $0.isDownload == true }.map(\.id)))
    }

    private func follow(_ found: [UUID: ShelfFile]) {
        let updated = items.map { item in
            guard let file = found[item.id] else { return item }
            var item = item
            item.content = .file(file)
            return item
        }.withoutDuplicates()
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
