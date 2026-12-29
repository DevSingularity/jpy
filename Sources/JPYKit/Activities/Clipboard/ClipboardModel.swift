import AppKit
import Observation

@MainActor @Observable
final class ClipboardModel: ActivityModel {
    enum Status { case loading, ready, failed }

    /// Newest first.
    private(set) var items: [ClipboardItem] = [] { didSet { finder.update(items) } }
    private(set) var status = Status.loading
    /// macOS does not let jpy read other apps' copies.
    private(set) var isBlocked = false
    private(set) var saveFailed = false
    /// The last deleted copy, while the browser is open.
    private(set) var deleted: ClipboardEntry?
    let finder = ClipboardFinder()

    @ObservationIgnored let preferences: Preferences
    @ObservationIgnored let pictures = ClipboardPictures()
    @ObservationIgnored private var store: ClipboardStore?
    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private var watcher: ClipboardWatcher?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var recognition: Task<Void, Never>?
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isPasting = false

    /// Nothing is opened or created before `start`.
    init(preferences: Preferences, folder: URL = ClipboardStore.standardFolder, pasteboard: NSPasteboard = .general) {
        self.preferences = preferences
        self.pasteboard = pasteboard
        store = ClipboardStore(folder: folder)
        store?.onFailure = { [weak self] in Task { @MainActor in self?.saveFailed = true } }
    }

    var compact: CompactItem? { nil }

    // MARK: Lifecycle

    func start() {
        guard watcher == nil, let store else { return }
        let watcher = ClipboardWatcher(pasteboard: pasteboard) { [weak self] in self?.copied($0, from: $1) }
        self.watcher = watcher
        status = .loading
        refreshAccess()
        loading = Task {
            do {
                let loaded = try await store.load()
                guard !Task.isCancelled else { return }
                items = loaded
                status = .ready
                prune()
                watcher.start()
                recognizeText()
            } catch {
                guard !Task.isCancelled else { return }
                self.watcher = nil
                status = .failed
            }
        }
    }

    func stop() {
        loading?.cancel()
        recognition?.cancel()
        recognition = nil
        watcher?.stop()
        watcher = nil
        items = []
        deleted = nil
    }

    func setVisible(_ visible: Bool) { if visible { refreshAccess() } }

    func refreshAccess() {
        guard !isDemo else { return }
        isBlocked = !ClipboardReader.isAllowed(pasteboard)
    }

    func loadDemo() {
        isDemo = true
        store = nil
        status = .ready
        let demo = ClipboardDemo.content(now: .now)
        pictures.samples = demo.pictures
        items = demo.items
    }

    /// Runs once the history is on screen, so a test can wait for it.
    func loaded() async { await loading?.value }

    // MARK: Keeping copies

    func checkNow() { watcher?.check() }

    private func copied(_ pasteboard: NSPasteboard, from frontApp: ClipboardSource) {
        let types = pasteboard.types ?? []
        let source = ClipboardReader.source(frontApp, types: types)
        guard !ClipboardReader.shouldSkip(types: types, source: source, ignored: preferences.values.clipboardIgnoredApps) else { return }
        refreshAccess()
        guard !isBlocked, let content = ClipboardReader.content(of: pasteboard) else { return }
        let date = Date.now
        guard case .image = content else {
            if let entry = ClipboardReader.entry(for: content, source: source, date: date) { keep(entry) }
            return
        }
        Task {
            let entry = await Task.detached(priority: .userInitiated) { ClipboardReader.entry(for: content, source: source, date: date) }.value
            guard watcher != nil, let entry else { return }
            keep(entry)
            recognizeText()
        }
    }

    /// A repeat moves up and keeps its pin and recognised text.
    func keep(_ entry: ClipboardEntry) {
        var entry = entry, updated = items
        if let index = updated.firstIndex(where: { $0.id == entry.item.id }) {
            let old = updated.remove(at: index)
            entry.item.isPinned = old.isPinned
            entry.item.found = old.found
        }
        updated.insert(entry.item, at: updated.firstIndex { $0.date <= entry.item.date } ?? updated.count)
        items = updated
        store?.save([entry])
        prune()
    }

    /// Drops copies past their time. Also called when the setting changes.
    func prune() {
        let expired = ClipboardRetention.expired(items, days: preferences.values.clipboardDays, now: .now)
        guard !expired.isEmpty else { return }
        store?.delete(items.filter { expired.contains($0.id) })
        items.removeAll { expired.contains($0.id) }
    }

    private func recognizeText() {
        guard recognition == nil, let store else { return }
        recognition = Task {
            while !Task.isCancelled, let item = items.first(where: { $0.kind == .image && $0.found == nil }), let name = item.image {
                // Waits for the image to be written before reading it.
                _ = await store.payload(for: item)
                let url = store.imageURL(name)
                let text = await Task.detached(priority: .utility) { ClipboardTextRecognizer.text(in: url) }.value
                guard !Task.isCancelled else { return }
                store.setFound(text, id: item.id)
                if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].found = text }
            }
            if !Task.isCancelled { recognition = nil }
        }
    }

    // MARK: Editing

    func togglePin(_ item: ClipboardItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isPinned.toggle()
        store?.setPinned(items[index].isPinned, id: item.id)
    }

    func delete(_ item: ClipboardItem) {
        items.removeAll { $0.id == item.id }
        Task {
            // Read first: undo needs the whole copy, which leaves the disk at once.
            let payload = await payload(for: item)
            store?.delete([item])
            deleted = ClipboardEntry(item: item, payload: payload)
        }
    }

    func undoDelete() {
        guard let entry = deleted else { return }
        deleted = nil
        keep(entry)
    }

    func clear(keepsPinned: Bool) {
        deleted = nil
        items = keepsPinned ? items.filter(\.isPinned) : []
        store?.clear(keepsPinned: keepsPinned)
    }

    func browserOpened() {
        refreshAccess()
        finder.reset()
    }

    func browserClosed() {
        deleted = nil
        finder.reset()
    }

    // MARK: Using copies

    /// What Return does. Without Accessibility it can only copy.
    var pastesDirectly: Bool { isDemo || preferences.values.pastesDirectly && Paster.canPaste }

    func imageURL(for item: ClipboardItem) -> URL? { item.image.flatMap { store?.imageURL($0) } }

    func payload(for item: ClipboardItem) async -> ClipboardPayload {
        await store?.payload(for: item) ?? ClipboardPayload(text: item.text)
    }

    func paste(_ item: ClipboardItem, plain: Bool = false, with paster: Paster) {
        use(item) { payload in paster.paste { ClipboardWriter.write(item, payload, plain: plain, to: $0) } }
    }

    func copy(_ item: ClipboardItem, plain: Bool = false, dismiss: @escaping () -> Void) {
        use(item) { [pasteboard] payload in
            pasteboard.clearContents()
            ClipboardWriter.write(item, payload, plain: plain, to: pasteboard)
            pasteboard.addTypes([Paster.ownType], owner: nil)
            pasteboard.setData(Data(), forType: Paster.ownType)
            dismiss()
        }
    }

    private func use(_ item: ClipboardItem, _ action: @escaping (ClipboardPayload) -> Void) {
        guard !isDemo, !isPasting else { return }
        isPasting = true
        Task {
            let payload = await payload(for: item)
            isPasting = false
            action(payload)
        }
    }

    /// Images go as files, which every app accepts.
    func dragObjects(for item: ClipboardItem) -> [any NSPasteboardWriting] {
        guard let store else { return [] }
        if let image = imageURL(for: item) { return [image as NSURL] }
        return ClipboardWriter.objects(for: item, store.payloadNow(for: item))
    }
}
