import AppKit
import Foundation
import Observation

@MainActor @Observable
final class NotesModel: ActivityModel {
    typealias LoadState = Note.LoadState

    let preferences: Preferences
    /// Never empty: with nothing on disk there is one blank note.
    var notes = [Note(id: 1)]
    var selectedID = 1
    private(set) var saveError: String?
    /// The folder somebody chose. nil while notes live in jpy's own.
    private(set) var folder: NoteFolder?
    /// Why that folder could not be opened.
    var folderFailure: String?
    /// False until the files of the folder are known.
    var isListed = false
    /// Somebody else changed the note that was being written, so now there are two.
    private(set) var keptBoth = false
    /// The text just cleared from the only note, or a note just deleted.
    private(set) var undoable: Note?
    private(set) var justCopied = false
    private(set) var hasPendingSave = false
    /// Where the cursor is in the open note, in UTF-16 units.
    @ObservationIgnored var cursor = 0

    /// The text view in use, for buttons outside it.
    @ObservationIgnored weak var editor: NoteTextView?
    @ObservationIgnored let store: NoteStore
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let notificationCenter: NotificationCenter
    @ObservationIgnored private let trash: @Sendable (URL) throws -> Void
    @ObservationIgnored private(set) var isDemo = false
    /// What was asked for before the folder was listed.
    @ObservationIgnored var waiting: [() -> Void] = []
    @ObservationIgnored var listing: Task<Void, Never>?
    /// Lines from Search that wait for the folder to be listed.
    @ObservationIgnored var pendingLines: [String] = []
    @ObservationIgnored private(set) var isVisible = false
    @ObservationIgnored private var hasUnsavedFile = false
    @ObservationIgnored private(set) var hasOpened = false
    /// The choice that is open now, as it was made.
    @ObservationIgnored private var chosen: String?
    @ObservationIgnored private var folderWatch: ChoiceWatch<String?>?
    @ObservationIgnored private var watcher: NoteWatcher?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?
    @ObservationIgnored private let focused = NSHashTable<NotchState>.weakObjects()

    convenience init(preferences: Preferences? = nil) {
        self.init(directory: NoteStore.defaultDirectory, preferences: preferences)
    }

    init(
        directory: URL,
        debounce: Duration = .milliseconds(450),
        notificationCenter: NotificationCenter = .default,
        preferences: Preferences? = nil,
        trash: (@Sendable (URL) throws -> Void)? = nil
    ) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.trash = trash ?? { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
        self.store = NoteStore(directory: directory)
        self.debounce = debounce
        self.notificationCenter = notificationCenter
    }

    var compact: CompactItem? { nil }
    var options: NotesOptions { preferences.values.notesOptions }

    // MARK: The open note

    var index: Int { notes.firstIndex { $0.id == selectedID } ?? 0 }
    var note: Note { notes[index] }
    var loadState: LoadState { note.state }
    /// Where the open note is, or will be.
    var fileURL: URL { url(of: note) }
    func url(of note: Note) -> URL { folder.map { note.file?.url ?? $0.url } ?? store.url(for: note.id) }

    var text: String {
        get { note.text }
        set {
            guard newValue != note.text else { return }
            notes[index].text = newValue
            // Typing in the note that was cleared settles it. A deleted note can still come back.
            if !newValue.isEmpty, undoable?.id == note.id { undoable = nil }
            scheduleSave()
        }
    }

    var counterText: String? { NoteStats.label(text, counter: options.counter) }
    var canClear: Bool { !text.isEmpty || notes.count > 1 || folder != nil && note.file != nil }
    var canUndoClear: Bool { undoable != nil }
    var canCopy: Bool { !text.isEmpty }

    var isUnreadable: Bool {
        switch loadState {
        case .unreadable, .refused, .inCloud: true
        case .loaded, .notLoaded: isWaiting || folderFailure != nil
        }
    }
    /// While the files of a chosen folder are looked up.
    var isWaiting: Bool { folder != nil && !isListed && folderFailure == nil }

    // MARK: Lifecycle

    func start() {
        guard !isDemo else { return }
        if terminationObserver == nil {
            terminationObserver = notificationCenter.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.leave() }
            }
        }
        guard folderWatch == nil else { return }
        folderWatch = ChoiceWatch { [preferences] in preferences.values.notesOptions.folder } onChange: { [weak self] _ in self?.changeFolder() }
    }

    func setVisible(_ visible: Bool) {
        guard !isDemo else { return }
        isVisible = visible
        watch()
        if visible { look(sorts: true) } else { leave() }
    }

    /// Opens what the preferences name now. Files stay where they are.
    func changeFolder() {
        guard !hasOpened || options.folder != chosen else { return }
        if hasOpened { leave() }
        // What the old place could not take comes along, or it would be gone.
        let texts = notes.filter(\.needsSaving).map(\.text)
        if !texts.isEmpty { store.keepUnsaved(store.unsavedTexts().filter { !texts.contains($0) } + texts) }
        (hasOpened, chosen) = (true, options.folder)
        listing?.cancel()
        listing = nil
        folder = options.folder.map { NoteFolder(url: URL(fileURLWithPath: $0, isDirectory: true), trash: trash) }
        (isListed, folderFailure, saveError, undoable, keptBoth) = (false, nil, nil, nil, false)
        (notes, selectedID, cursor) = ([Note(id: 1)], 1, 0)
        hasUnsavedFile = false
        if folder == nil { openOwn() }
        watch()
        if folder != nil, isVisible || !waiting.isEmpty || !texts.isEmpty { look(sorts: true) }
    }

    /// Texts that no file took the last time become notes of their own.
    func bringBackUnsaved() {
        let texts = store.unsavedTexts()
        guard !texts.isEmpty else { return }
        for text in texts { insert(Note(id: newID, text: text, state: .loaded)) }
        flush()
        if !hasUnsavedFile { store.keepUnsaved([]) }
    }

    private func openOwn() {
        let ids = store.ids()
        notes = (ids.isEmpty ? [1] : ids).map(load)
        let place = store.place()
        selectedID = notes.first { $0.id == place?.note }?.id ?? notes[0].id
        cursor = selectedID == place?.note ? max(0, place?.cursor ?? 0) : 0
        isListed = true
        bringBackUnsaved()
    }

    private func watch() {
        let wanted = isVisible && folderWatch != nil ? folder?.url : nil
        guard watcher?.presentedItemURL != wanted else { return }
        watcher?.stop()
        watcher = wanted.map { url in NoteWatcher(url) { [weak self] in Task { @MainActor in self?.heard() } } }
    }

    func stop() {
        leave()
        (folderWatch, isVisible) = (nil, false)
        watch()
        if let observer = terminationObserver {
            notificationCenter.removeObserver(observer)
            terminationObserver = nil
        }
    }

    func retryLoad() {
        guard !isDemo else { return }
        saveError = nil
        guard folder != nil else { return notes[index] = load(note.id) }
        folderFailure = nil
        guard isListed else { return look(sorts: true) }
        notes[index].state = .notLoaded
        loadSelected()
    }

    func load(_ id: Int) -> Note {
        switch store.load(id) {
        case .missing: Note(id: id, state: .loaded)
        case .loaded(let text): Note(id: id, text: text, saved: text, state: .loaded, file: store.file(id))
        case .unreadable(let message): Note(id: id, state: .unreadable(message))
        }
    }

    /// A folder that is away takes nothing, and jpy may quit before it is back. Then the lines are notes of their own the next time.
    func keepPendingLines() {
        guard !pendingLines.isEmpty else { return }
        store.keepUnsaved(store.unsavedTexts() + pendingLines)
        pendingLines = []
    }

    private func leave() {
        if isListed {
            listing?.cancel()
            listing = nil
        }
        keepPendingLines()
        flush()
        guard !isDemo else { return }
        guard folder != nil else {
            if loadState == .loaded { store.savePlace(NotePlace(note: selectedID, cursor: cursor)) }
            return
        }
        nameFile(isDone: false)
        if loadState == .loaded, let file = note.file { store.savePlace(NoteFilePlace(path: file.url.path, cursor: cursor)) }
    }

    /// Writes every note that changed. One that cannot be written stays in memory and is tried again.
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        hasPendingSave = false
        guard !isDemo else { return }
        var failure: String?
        for note in notes where note.needsSaving {
            do { try save(note) } catch { failure = error.localizedDescription }
        }
        if saveError != failure { saveError = failure }
        guard folder != nil, failure != nil || hasUnsavedFile else { return }
        hasUnsavedFile = failure != nil
        store.keepUnsaved(notes.filter(\.needsSaving).map(\.text))
    }

    private func save(_ note: Note) throws {
        guard let folder else {
            try keepForeignText(of: note)
            try store.save(note.fileText, id: note.id)
            change(note.id) { ($0.saved, $0.file) = (note.fileText, store.file(note.id)) }
            return
        }
        let (file, isCopy) = try folder.save(note.fileText, to: note.file, knowing: note.saved ?? "", name: note.name ?? NoteName.file(note.firstLine ?? ""), ending: ending)
        change(note.id) {
            ($0.saved, $0.file) = (note.fileText, file)
            if note.name != nil { $0.name = file.name }
        }
        guard isCopy, let other = note.file.flatMap({ NoteFile($0.url) }), let place = notes.firstIndex(where: { $0.id == note.id }) else { return }
        notes.insert(Note(id: newID, name: other.name, file: other), at: place + 1)
        keptBoth = true
    }

    func change(_ id: Int, _ change: (inout Note) -> Void) {
        if let place = notes.firstIndex(where: { $0.id == id }) { change(&notes[place]) }
    }

    /// Another app may have written to the file since, as jpy itself shows it in Finder. That text becomes a note of its own.
    private func keepForeignText(of note: Note) throws {
        switch store.load(note.id) {
        case .loaded(let text) where !text.isEmpty && text != note.saved && text != note.fileText:
            let kept = Note(id: newID, text: text, saved: text, state: .loaded)
            try store.save(text, id: kept.id)
            // Known from now on, or a full disk would bring it back with every try.
            if let index = notes.firstIndex(where: { $0.id == note.id }) { notes[index].saved = text }
            notes.append(kept)
            keptBoth = true
        case .unreadable(let message): throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: message])
        case .loaded, .missing: break
        }
    }

    /// Never one that a removed note may want back, or that is on disk already.
    var newID: Int { (notes.map(\.id) + (folder == nil ? store.ids() : []) + [undoable?.id ?? 0]).max()! + 1 }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = nil
        hasPendingSave = !isDemo && note.needsSaving
        guard hasPendingSave else { return }
        let delay = debounce
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.flush()
        }
    }

    // MARK: Several notes

    func select(_ id: Int) {
        guard id != selectedID, notes.contains(where: { $0.id == id }) else { return }
        flush()
        nameFile(isDone: true)
        keptBoth = false
        selectedID = id
        freshen()
        cursor = (text as NSString).length
    }

    /// Opens a blank note, using one that is already there.
    func add() {
        if let blank = notes.first(where: { $0.state == .loaded && $0.text.isEmpty && $0.name == nil }) { return select(blank.id) }
        insert(Note(id: newID, state: .loaded))
    }

    /// Opens a new note. In a chosen folder the last one stands first.
    func insert(_ note: Note) {
        flush()
        nameFile(isDone: true)
        folder == nil ? notes.append(note) : notes.insert(note, at: 0)
        (selectedID, keptBoth) = (note.id, false)
        cursor = (note.text as NSString).length
    }

    /// Opens the note that starts with this heading or one of the known ones, or a new one with the heading in it.
    func open(heading: String, known: [String] = []) {
        whenReady { [self] in
            for title in (known + [heading]).map({ Note(id: 0, text: $0).title }) {
                if let note = notes.first(where: { $0.state == .loaded && $0.firstLine == title }) { return select(note.id) }
                if let file = folder?.file(named: NoteName.file(title)) { return open(file) }
            }
            let text = heading + "\n", title = Note(id: 0, text: heading).title
            guard folder != nil else {
                add()
                self.text = text
                return cursor = (text as NSString).length
            }
            insert(Note(id: newID, name: NoteName.file(title), text: text, state: .loaded))
            scheduleSave()
        }
    }

    /// Adds a line to the open note. False when that note cannot take it, or not yet.
    func append(_ line: String) -> Bool {
        if folder != nil {
            guard isListed else {
                pendingLines.append(line)
                if listing == nil { look(sorts: true) }
                return false
            }
            freshen()
            if loadState != .loaded { add() }
        } else { freshen() }
        guard loadState == .loaded else { return false }
        text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + line
        flush()
        return !text.isEmpty && saveError == nil
    }

    /// Puts the cursor where the note was opened, ready to type. The view and the files may still be on their way.
    func takeKeyboard() async {
        for _ in 0..<80 {
            if !isUnreadable, let editor, let window = editor.window, editor.string == text {
                window.makeKey()
                window.makeFirstResponder(editor)
                editor.setSelectedRange(NSRange(location: min(cursor, (text as NSString).length), length: 0))
                return editor.scrollRangeToVisible(editor.selectedRange())
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    /// Empties the only note, or removes this one when there are more. In a chosen folder its file goes to the Trash.
    func clear() {
        guard loadState == .loaded, canClear else { return }
        guard folder == nil || isDemo else { return moveToTrash() }
        let removed = note
        guard notes.count > 1 else {
            text = ""
            undoable = removed
            return
        }
        if !isDemo {
            do {
                try keepForeignText(of: removed)
                try store.delete(removed.id)
            } catch { return saveError = error.localizedDescription }
        }
        let position = index
        notes.remove(at: position)
        selectedID = notes[min(position, notes.count - 1)].id
        cursor = (text as NSString).length
        undoable = removed.text.isEmpty ? nil : removed
    }

    private func moveToTrash() {
        // The last words come along, and what somebody else wrote there meanwhile stays.
        if note.needsSaving { flush() }
        var removed = note
        if let file = removed.file, NoteFile(file.url) != nil {
            do { try trash(file.url) } catch { return saveError = error.localizedDescription }
            if removed.name != nil { removed.name = folder?.path(of: file) }
        }
        let position = index
        notes.remove(at: position)
        if notes.isEmpty { notes = [Note(id: removed.id + 1, state: .loaded)] }
        selectedID = notes[min(position, notes.count - 1)].id
        freshen()
        cursor = (text as NSString).length
        (removed.saved, removed.file) = (nil, nil)
        undoable = removed.text.isEmpty ? nil : removed
    }

    func undoClear() {
        guard var restored = undoable else { return }
        undoable = nil
        if folder != nil {
            insert(restored)
            notes.removeAll { $0.id != restored.id && $0.text.isEmpty && $0.file == nil && $0.state == .loaded }
            return scheduleSave()
        }
        if let index = notes.firstIndex(where: { $0.id == restored.id }) {
            notes[index].text = restored.text
        } else {
            restored.saved = nil
            notes.insert(restored, at: notes.firstIndex { $0.id > restored.id } ?? notes.count)
        }
        selectedID = restored.id
        cursor = (restored.text as NSString).length
        scheduleSave()
    }

    // MARK: Actions

    func copyAll(to pasteboard: NSPasteboard = Clipboard.general) {
        guard !text.isEmpty else { return }
        Clipboard.write(to: pasteboard, isOwn: true) { $0.setString(text, forType: .string) }
        justCopied = true
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled, let self else { return }
            self.justCopied = false
        }
    }

    /// Asks where to save a copy of the open note as a text file.
    func export(state: NotchState) {
        guard !isDemo, !text.isEmpty else { return }
        let text = text, panel = NSSavePanel()
        panel.nameFieldStringValue = note.fileName
        panel.allowedContentTypes = [.plainText]
        // The island floats above the menu bar and would cover the panel.
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        state.holds += 1
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            MainActor.assumeIsolated {
                state.holds -= 1
                guard response == .OK, let url = panel.url else { return }
                do { try Data(text.utf8).write(to: url, options: .atomic) } catch { self?.saveError = error.localizedDescription }
            }
        }
    }

    func stepTextSize(by offset: Int) {
        preferences.values.notesOptions.textSize = options.textSize.stepped(by: offset)
    }

    func showInFinder() {
        flush()
        if note.file == nil { NSWorkspace.shared.open(folder?.url ?? store.directory) } else { NSWorkspace.shared.activateFileViewerSelecting([fileURL]) }
    }

    func setFocused(_ focused: Bool, state: NotchState) {
        guard focused != self.focused.contains(state) else { return }
        focused ? self.focused.add(state) : self.focused.remove(state)
        state.holds = max(0, state.holds + (focused ? 1 : -1))
    }

    func loadDemo() {
        isDemo = true
        saveTask?.cancel()
        saveTask = nil
        hasPendingSave = false
        saveError = nil
        undoable = nil
        notes = Note.demo
        selectedID = 1
        cursor = 0
    }

    /// As if a folder had been chosen, for renders.
    func showDemo(_ notes: [Note], failure: String? = nil, keptBoth: Bool = false) {
        folder = NoteFolder(url: URL(fileURLWithPath: "/Users/sam/Documents/Vault"))
        preferences.values.notesOptions.folder = "/Users/sam/Documents/Vault"
        (self.notes, selectedID, isListed, folderFailure, self.keptBoth) = (notes, notes[0].id, true, failure, keptBoth)
    }
}

extension Note {
    static let demo = [
        Note(id: 1, text: "Design review at 2:30\n- [x] Check dark contrast on tiles\n- [ ] Test daylight saving in Clocks\n- [ ] Send the new build to Maya\nTickets 3 * 48 + 12 =", state: .loaded),
        Note(id: 2, text: "Groceries\n- [ ] Oat milk\n- [ ] Lemons", state: .loaded),
        Note(id: 3, text: "Ideas for the talk in March", state: .loaded),
    ]
}
