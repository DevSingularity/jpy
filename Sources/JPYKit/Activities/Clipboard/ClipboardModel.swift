import AppKit
import Observation

@MainActor @Observable
final class ClipboardModel: ActivityModel {
    enum Status { case loading, ready, failed, tooNew }

    private struct Unread: Identifiable {
        let id = UUID()
        let content: ClipboardReader.Content
        let source: ClipboardSource
        let date: Date
    }

    /// Newest first.
    private(set) var items: [ClipboardItem] = [] { didSet { finder.update(items, groups: options.groups) } }
    private(set) var status = Status.loading
    /// macOS does not let jpy read other apps' copies.
    private(set) var isBlocked = false
    /// Set until a new person was told that copies are kept.
    var isWaiting = false { didSet { if isWaiting != oldValue { optionsChanged() } } }
    private(set) var saveFailed = false
    /// The newest copy did not fit. Cleared by the next one that does.
    private(set) var wasTooLarge = false
    /// What each delete removed, newest last, while the browser is open.
    private(set) var deleted: [[ClipboardEntry]] = []
    /// What the last command did, until the next one.
    var message: String?
    let finder = ClipboardFinder()

    @ObservationIgnored let preferences: Preferences
    @ObservationIgnored var clock = ClockCheck()
    @ObservationIgnored let pictures = ClipboardPictures()
    @ObservationIgnored private var store: ClipboardStore?
    @ObservationIgnored private let given: NSPasteboard?
    @ObservationIgnored private lazy var pasteboard = given ?? Clipboard.general
    @ObservationIgnored private var watcher: ClipboardWatcher?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Large copies still being converted. One that is taken out before that is done is not kept.
    @ObservationIgnored private var unread: [Unread] = []
    /// Converts them one after another.
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// For the code and for the text of a picture, each. A busy Mac needs more than 20 seconds, and what gives up is not found until the next launch.
    @ObservationIgnored private let readingLimit: DispatchTimeInterval
    @ObservationIgnored private var recognition: Task<Void, Never>?
    @ObservationIgnored private var dayChange: NSObjectProtocol?
    @ObservationIgnored private(set) var isDemo = false
    @ObservationIgnored private var quitting: NSObjectProtocol?
    @ObservationIgnored var sequence = ClipboardSequence()
    @ObservationIgnored var lastTurn: Task<Void, Never>?
    /// Adds a snippet to Search under a name. False when it could not be saved. Until it is set, the action is left out.
    @ObservationIgnored var saveSnippet: ((_ name: String, _ text: String) -> Bool)?
    /// The one of Search. Until it is set, translating is left out.
    @ObservationIgnored var translator: Translator?
    /// What the list of other ways shows for the copy it is about.
    var translation: (id: ClipboardItem.ID, outcome: Translator.Outcome)?
    var table: (id: ClipboardItem.ID, answer: TableReader.Answer)?
    /// Apple's model, from macOS 26. Replaceable in tests.
    @ObservationIgnored var writer = CopyWriter.system
    /// nil until the history was opened once.
    var writerState: CopyWriter.State?
    var reworded: (id: ClipboardItem.ID, texts: [Rewording: CopyWriter.Outcome])?
    /// Goes up when Return asks for another try.
    var rewriteAttempts = 0
    @ObservationIgnored var tableReading: (id: ClipboardItem.ID, task: Task<TableReader.Answer, Never>)?
    /// Replaceable in tests.
    @ObservationIgnored var readTable: (URL) async -> TableReader.Answer = { await TableReader.read($0, helper: ClipboardImageReader.helper) }
    /// Replaceable in tests.
    @ObservationIgnored var isAllowed: (NSPasteboard) -> Bool = ClipboardReader.isAllowed
    /// macOS began to refuse copies, which nobody would notice until one is missing.
    @ObservationIgnored var warnBlocked: () -> Void = {}
    /// Replaceable in tests, which must neither ask macOS nor depend on its answer.
    @ObservationIgnored var isTrusted: () -> Bool = { Paster.canPaste }
    @ObservationIgnored var askForAccess: () -> Void = Paster.requestAccess
    /// Shows a notice beside the camera.
    @ObservationIgnored var say: (HUDEvent) -> Void = { _ in }
    /// Goes up when macOS changes its answer, so what is on screen follows.
    var accessChanges = 0
    var isAwaitingAccess = false
    /// Found without a history file and moved beside it. Said in Settings until somebody has read it.
    var keptPictures = 0
    @ObservationIgnored var accessObserver: NSObjectProtocol?
    @ObservationIgnored var picturesFolder = ShelfMade.folder
    @ObservationIgnored var isPasting = false
    @ObservationIgnored private var isStarted = false
    /// The notch and a window can both show the history.
    @ObservationIgnored var openBrowsers = 0
    @ObservationIgnored private let playSound: () -> Void
    @ObservationIgnored private let quiet: () -> TimeInterval
    @ObservationIgnored private var watch: ChoiceWatch<ClipboardOptions>?

    /// Nothing is opened or created before `start`.
    init(preferences: Preferences, folder: URL = ClipboardStore.standardFolder, pasteboard: NSPasteboard? = nil, readingLimit: DispatchTimeInterval = .seconds(120),
         quiet: @escaping () -> TimeInterval = ClipboardWatcher.sinceKeyOrClick, playSound: @escaping () -> Void = { NSSound(named: "Pop")?.play() }) {
        self.preferences = preferences
        given = pasteboard
        self.readingLimit = readingLimit
        self.playSound = playSound
        self.quiet = quiet
        store = ClipboardStore(folder: folder)
        store?.onSaving = { [weak self] works in Task { @MainActor in self?.saveFailed = !works } }
        watch = ChoiceWatch { preferences.values.clipboardOptions } onChange: { [weak self] _ in self?.optionsChanged() }
    }

    var options: ClipboardOptions { preferences.values.clipboardOptions }

    private var keepsCopies: Bool { options.keepsHistory && !isWaiting }

    var compact: CompactItem? { nil }

    // MARK: Lifecycle

    func start() {
        guard !isStarted, let store else { return }
        isStarted = true
        // Made now, so a copy during loading still counts as new.
        watcher = keepsCopies ? makeWatcher() : nil
        status = .loading
        Clipboard.beforeWrite[pasteboard.name] = { [weak self] in self?.catchUp() }
        refreshAccess()
        watchAccess()
        loading = Task {
            do {
                let loaded = try await store.load()
                guard !Task.isCancelled else { return }
                items = loaded
                keptPictures = store.newKeptPictures
                status = .ready
                forgetUses()
                prune()
                // Copies grow old even when nothing new is copied.
                dayChange = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.prune() }
                }
                quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.finish() }
                }
                // The switch can have changed while loading.
                watcher = keepsCopies ? watcher ?? makeWatcher() : nil
                watcher?.start()
                readImages()
            } catch {
                guard !Task.isCancelled else { return }
                watcher = nil
                Clipboard.beforeWrite[pasteboard.name] = nil
                isStarted = false
                status = error is ClipboardStore.TooNew ? .tooNew : .failed
            }
        }
    }

    func stop() {
        loading?.cancel()
        unread = []
        recognition?.cancel()
        recognition = nil
        dayChange.map(NotificationCenter.default.removeObserver)
        dayChange = nil
        quitting.map(NotificationCenter.default.removeObserver)
        quitting = nil
        accessObserver.map(DistributedNotificationCenter.default().removeObserver)
        accessObserver = nil
        watcher?.stop()
        watcher = nil
        if isStarted { Clipboard.beforeWrite[pasteboard.name] = nil }
        items = []
        deleted = []
        wasTooLarge = false
        sequence.reset()
        isStarted = false
    }

    /// Takes what was copied a moment ago and waits until all of it is on disk.
    func finish() {
        catchUp()
        let last = unread
        unread = []
        last.compactMap { ClipboardReader.entry(for: $0.content, source: $0.source, date: $0.date) }.forEach(keep)
        store?.finish()
    }

    private func makeWatcher() -> ClipboardWatcher {
        ClipboardWatcher(pasteboard: pasteboard, quiet: quiet) { [weak self] in self?.copied($0, from: $1) ?? true }
    }

    private func optionsChanged() {
        forgetUses()
        finder.update(items, groups: options.groups)
        // While loading, `start` turns the watcher on itself.
        guard isStarted, status == .ready else { return }
        if !keepsCopies {
            watcher?.stop()
            watcher = nil
        } else if watcher == nil {
            watcher = makeWatcher()
            watcher?.start()
        }
    }

    func setVisible(_ visible: Bool) { if visible { refreshAccess() } }

    func refreshAccess() {
        guard !isDemo else { return }
        isBlocked = !isAllowed(pasteboard)
    }

    func loadDemo() {
        isDemo = true
        isTrusted = { true }
        store = nil
        status = .ready
        saveSnippet = { _, _ in true }
        (writer, writerState) = writer == nil ? (nil, nil) : (.demo, .ready)
        let demo = ClipboardDemo.content(now: .now)
        pictures.samples = demo.pictures
        items = demo.items
    }

    /// Runs once the history is on screen, so a test can wait for it.
    func loaded() async { await loading?.value }

    /// Runs once every picture was read, or gave up.
    func picturesRead() async { await recognition?.value }

    // MARK: Keeping copies

    var isWatching: Bool { watcher != nil }
    var isPolling: Bool { watcher?.isPolling == true }
    func checkNow() { watcher?.check() }

    /// Looks right away, before jpy writes to the pasteboard or shows the history. Loading would drop what is found.
    func catchUp() { if status == .ready { checkNow() } }

    /// Waits for large copies that are still being converted.
    func caughtUp() async {
        catchUp()
        await reading?.value
    }

    /// Returns false when there is nothing to read yet, so the watcher looks again.
    private func copied(_ pasteboard: NSPasteboard, from frontApp: ClipboardSource) -> Bool {
        let types = pasteboard.types ?? []
        guard !types.isEmpty else { return false }
        let source = ClipboardReader.source(frontApp, types: types), isRemote = source == .otherDevice
        // Reading a file from another device fetches all of it, into a folder macOS empties later.
        if isRemote, types.contains(.fileURL) { return true }
        guard !ClipboardReader.shouldSkip(types: types, source: source, ignored: preferences.values.clipboardIgnoredApps) else { return true }
        let wasBlocked = isBlocked
        refreshAccess()
        guard !isBlocked else {
            if !wasBlocked { warnBlocked() }
            return true
        }
        guard let content = ClipboardReader.content(of: pasteboard, within: isRemote ? ClipboardWatcher.longestWait : nil) else { return false }
        sequence.reset()
        wasTooLarge = content == .tooLarge
        let date = Date.now
        guard content.isHeavy else {
            if let entry = ClipboardReader.entry(for: content, source: source, date: date) { keep(entry); confirmCopy() }
            return true
        }
        let copy = Unread(content: content, source: source, date: date)
        unread.append(copy)
        reading = Task { [before = reading] in
            await before?.value
            guard unread.contains(where: { $0.id == copy.id }) else { return }
            let entry = await Task.detached(priority: .userInitiated) { ClipboardReader.entry(for: content, source: source, date: date) }.value
            guard let place = unread.firstIndex(where: { $0.id == copy.id }) else { return }
            unread.remove(at: place)
            guard watcher != nil, let entry else { return }
            keep(entry)
            confirmCopy()
            readImages()
        }
        return true
    }

    private func confirmCopy() { if options.playsSound { playSound() } }

    /// A repeat moves up and keeps its pin, its name and what was found in it.
    func keep(_ entry: ClipboardEntry) {
        var entry = entry, updated = items
        if let index = updated.firstIndex(where: { $0.id == entry.item.id }) {
            let old = updated.remove(at: index)
            entry.item.isPinned = old.isPinned
            entry.item.group = old.group
            entry.item.found = old.found
            entry.item.code = old.code
            entry.item.name = old.name
        }
        updated.insert(entry.item, at: updated.firstIndex { $0.place <= entry.item.place } ?? updated.count)
        items = updated
        store?.save([entry])
        prune()
    }

    /// Drops copies past their time. Also called when the setting changes.
    func prune() {
        guard clock.isPlausible(.now) else { return }
        let expired = expired(days: preferences.values.clipboardDays, limit: options.limit)
        guard !expired.isEmpty else { return }
        store?.delete(items.filter { expired.contains($0.id) })
        items.removeAll { expired.contains($0.id) }
    }

    /// What other settings would remove right now.
    func expired(days: Int, limit: Int) -> Set<String> {
        ClipboardRetention.expired(items, days: days, limit: limit, now: .now)
    }

    /// Images from before codes were looked for get a second look.
    private func readImages() {
        guard recognition == nil, let store else { return }
        recognition = Task {
            while !Task.isCancelled, let item = items.first(where: { $0.kind == .image && ($0.found == nil || $0.code == nil) }), let name = item.image {
                // Waits for the image to be written before reading it.
                _ = await store.payload(for: item)
                let url = store.imageURL(name)
                let reading = await ClipboardImageReader.readApart(url, within: readingLimit, helper: ClipboardImageReader.helper)
                guard !Task.isCancelled else { return }
                store.setReading(reading, id: item.id)
                // What took too long gets its next try at the next launch.
                update(item) { ($0.found, $0.code) = (reading.text ?? "", reading.code ?? "") }
            }
            if !Task.isCancelled { recognition = nil }
        }
    }

    // MARK: Editing

    private func update(_ item: ClipboardItem, _ change: (inout ClipboardItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var updated = items[index]
        change(&updated)
        items[index] = updated
    }

    /// An empty name brings back the content.
    func rename(_ item: ClipboardItem, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? nil : trimmed
        update(item) { $0.name = name }
        store?.setName(name, id: item.id)
    }

    func togglePin(_ item: ClipboardItem) { setPinned(!item.isPinned, group: nil, for: item) }

    func setPinned(_ isPinned: Bool, group: UUID?, for item: ClipboardItem) {
        update(item) { ($0.isPinned, $0.group) = (isPinned, group) }
        store?.setPinned(isPinned, group: group, id: item.id)
    }

    /// Pins into the next named group, and after the last one into none.
    func stepGroup(_ item: ClipboardItem) {
        let ids = options.groups.map(\.id)
        guard !ids.isEmpty else { return }
        let current = item.group.flatMap { ids.firstIndex(of: $0) }
        let next = item.isPinned ? current.map { $0 + 1 } ?? 0 : 0
        setPinned(true, group: ids.indices.contains(next) ? ids[next] : nil, for: item)
    }

    func groupName(of item: ClipboardItem) -> String? { options.groups.first { $0.id == item.group }?.title }

    func delete(_ item: ClipboardItem) { delete([item]) }

    /// What a span would remove. Pinned copies stay.
    func recent(_ span: ClipboardSpan) -> [ClipboardItem] {
        let start = span.start(before: isDemo ? ClipboardDemo.noon(.now) : .now)
        return items.filter { !$0.isPinned && $0.date >= start }
    }

    func delete(_ gone: [ClipboardItem]) {
        guard !gone.isEmpty else { return }
        let ids = Set(gone.map(\.id))
        items.removeAll { ids.contains($0.id) }
        guard let store else { return deleted.append(gone.map { ClipboardEntry(item: $0, payload: ClipboardPayload(text: $0.text)) }) }
        // Only the browser can undo, so nothing is held on to without it.
        guard openBrowsers > 0 else { return store.delete(gone) }
        store.take(gone) { entries in
            Task { @MainActor [weak self] in
                if let self, openBrowsers > 0 { deleted.append(entries) }
            }
        }
    }

    func undoDelete() {
        guard let batch = deleted.popLast() else { return }
        let known = Set(items.map(\.id))
        let entries = batch.filter { !known.contains($0.item.id) }
        items = (items + entries.map(\.item)).sorted { $0.place > $1.place }
        store?.save(entries)
    }

    func clear(keepsPinned: Bool) {
        deleted = []
        unread = []
        items = keepsPinned ? items.filter(\.isPinned) : []
        store?.clear(keepsPinned: keepsPinned)
        if !keepsPinned { keptPictures = 0 }
    }

    func showKeptPictures() { if let store { NSWorkspace.shared.open(store.keptPicturesFolder) } }

    func noteKeptPictures() {
        keptPictures = 0
        store?.noteKeptPictures()
    }

    func browserOpened() {
        openBrowsers += 1
        catchUp()
        message = nil
        prune()
        refreshAccess()
        Task { await refreshWriter() }
        // A second one must not throw away what is being typed in the first.
        if openBrowsers == 1 || !finder.isTyping { finder.reset() }
    }

    func browserClosed() {
        openBrowsers = max(0, openBrowsers - 1)
        guard openBrowsers == 0 else { return }
        pictures.forgetPreviews()
        deleted = []
        message = nil
        translation = nil
        (table, tableReading, reworded) = (nil, nil, nil)
        finder.reset()
    }

    func turnOn() { preferences.values.clipboardOptions.keepsHistory = true }

    // MARK: Using copies

    func imageURL(for item: ClipboardItem) -> URL? { item.image.flatMap { store?.imageURL($0) } }

    func payload(for item: ClipboardItem) async -> ClipboardPayload {
        await store?.payload(for: item) ?? ClipboardPayload(text: item.text)
    }

    /// Pass the content for a copy that is not in the history. False when nothing happens, because the one before is still on its way.
    @discardableResult
    func paste(_ item: ClipboardItem, _ payload: ClipboardPayload? = nil, isShiftDown: Bool = false, with paster: Paster) -> Bool {
        let plain = options.isPlain(item.kind, isShiftDown: isShiftDown)
        guard pastesDirectly else {
            return copy(item, payload, plain: plain) { [weak self] in
                self?.onlyCopied()
                paster.dismiss()
            }
        }
        return press(item, payload, plain: plain, with: paster)
    }

    /// Always presses the keys, whatever Return is set to.
    @discardableResult
    func press(_ item: ClipboardItem, _ payload: ClipboardPayload? = nil, plain: Bool, with paster: Paster) -> Bool {
        let paster = paster.pressingPaste
        return use(item, payload) { payload in paster.paste { ClipboardWriter.write(item, payload, plain: plain, to: $0) } }
    }

    @discardableResult
    func copy(_ item: ClipboardItem, _ payload: ClipboardPayload? = nil, plain: Bool? = nil, dismiss: @escaping () -> Void) -> Bool {
        let plain = plain ?? options.isPlain(item.kind)
        return use(item, payload) { [weak self] payload in
            self?.put { ClipboardWriter.write(item, payload, plain: plain, to: $0) }
            dismiss()
        }
    }

    /// The address or words in a QR code.
    func copyCode(_ item: ClipboardItem, dismiss: @escaping () -> Void) {
        guard let code = item.code, !code.isEmpty else { return }
        use(item) { [weak self] _ in
            self?.put { $0.setString(code, forType: .string) }
            dismiss()
        }
    }

    /// Marked as jpy's own, so the history does not take it for a new copy.
    func put(_ write: (NSPasteboard) -> Void) {
        Clipboard.write(to: pasteboard, isOwn: true, write)
    }

    @discardableResult
    private func use(_ item: ClipboardItem, _ payload: ClipboardPayload? = nil, _ action: @escaping (ClipboardPayload) -> Void) -> Bool {
        guard !isDemo else { return true }
        guard !isPasting else { return false }
        isPasting = true
        Task {
            let loaded: ClipboardPayload
            if let payload { loaded = payload } else { loaded = await self.payload(for: item) }
            isPasting = false
            // Writing replaces what is on the pasteboard, which may have arrived this instant.
            catchUp()
            markUsed(item)
            action(loaded)
        }
        return true
    }

    private func markUsed(_ item: ClipboardItem) {
        guard options.movesUsed, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var updated = items, used = updated.remove(at: index)
        let now = Date.now
        used.used = now
        updated.insert(used, at: 0)
        items = updated
        store?.setUsed(now, id: item.id)
    }

    /// Back to the order of copying once used copies no longer move.
    private func forgetUses() {
        guard !options.movesUsed, items.contains(where: { $0.used != nil }) else { return }
        items = items.map { item in
            var item = item
            item.used = nil
            return item
        }.sorted { $0.date > $1.date }
        store?.forgetUses()
    }

    /// Images go as files, which every app accepts.
    func dragObjects(for item: ClipboardItem) -> [any NSPasteboardWriting] {
        guard let store else { return [] }
        if let image = imageURL(for: item) { return [image as NSURL] }
        return ClipboardWriter.objects(for: item, store.payloadNow(for: item))
    }
}
