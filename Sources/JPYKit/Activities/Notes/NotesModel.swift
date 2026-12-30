import AppKit
import Foundation
import Observation

@MainActor @Observable
final class NotesModel: ActivityModel {
    typealias LoadState = Note.LoadState

    let preferences: Preferences
    /// Never empty: with nothing on disk there is one blank note.
    private(set) var notes = [Note(id: 1)]
    private(set) var selectedID = 1
    private(set) var saveError: String?
    /// The text just cleared from the only note, or a note just deleted.
    private(set) var undoable: Note?
    private(set) var justCopied = false
    private(set) var hasPendingSave = false
    /// Where the cursor is in the open note, in UTF-16 units.
    @ObservationIgnored var cursor = 0

    /// The text view in use, for buttons outside it.
    @ObservationIgnored weak var editor: NoteTextView?
    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let notificationCenter: NotificationCenter
    @ObservationIgnored private var isDemo = false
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
        preferences: Preferences? = nil
    ) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.store = NoteStore(directory: directory)
        self.debounce = debounce
        self.notificationCenter = notificationCenter
    }

    var compact: CompactItem? { nil }
    var options: NotesOptions { preferences.values.notesOptions }

    // MARK: The open note

    private var index: Int { notes.firstIndex { $0.id == selectedID } ?? 0 }
    var note: Note { notes[index] }
    var loadState: LoadState { note.state }
    var fileURL: URL { store.url(for: note.id) }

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
    var canClear: Bool { !text.isEmpty || notes.count > 1 }
    var canUndoClear: Bool { undoable != nil }
    var canCopy: Bool { !text.isEmpty }

    var isUnreadable: Bool {
        if case .unreadable = loadState { return true }
        return false
    }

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
        guard notes.allSatisfy({ $0.state == .notLoaded }) else { return }
        let ids = store.ids()
        notes = (ids.isEmpty ? [1] : ids).map(load)
        let place = store.place()
        selectedID = notes.first { $0.id == place?.note }?.id ?? notes[0].id
        cursor = selectedID == place?.note ? max(0, place?.cursor ?? 0) : 0
    }

    func setVisible(_ visible: Bool) {
        if !visible { leave() }
    }

    func stop() {
        leave()
        if let observer = terminationObserver {
            notificationCenter.removeObserver(observer)
            terminationObserver = nil
        }
    }

    func retryLoad() {
        guard !isDemo else { return }
        notes[index] = load(note.id)
        saveError = nil
    }

    private func load(_ id: Int) -> Note {
        switch store.load(id) {
        case .missing: Note(id: id, state: .loaded)
        case .loaded(let text): Note(id: id, text: text, saved: text, state: .loaded)
        case .unreadable(let message): Note(id: id, state: .unreadable(message))
        }
    }

    private func leave() {
        flush()
        if !isDemo, loadState == .loaded { store.savePlace(NotePlace(note: selectedID, cursor: cursor)) }
    }

    /// Writes every note that changed. One that cannot be written stays in memory and is tried again.
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        hasPendingSave = false
        guard !isDemo else { return }
        var failure: String?
        for (index, note) in notes.enumerated() where note.needsSaving {
            do {
                try keepForeignText(of: note)
                try store.save(note.text, id: note.id)
                notes[index].saved = note.text
            } catch {
                failure = error.localizedDescription
            }
        }
        if saveError != failure { saveError = failure }
    }

    /// Another app may have written to the file since, as jpy itself shows it in Finder. That text becomes a note of its own.
    private func keepForeignText(of note: Note) throws {
        switch store.load(note.id) {
        case .loaded(let text) where !text.isEmpty && text != note.saved && text != note.text:
            let kept = Note(id: newID, text: text, saved: text, state: .loaded)
            try store.save(text, id: kept.id)
            // Known from now on, or a full disk would bring it back with every try.
            if let index = notes.firstIndex(where: { $0.id == note.id }) { notes[index].saved = text }
            notes.append(kept)
        case .unreadable(let message): throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: message])
        case .loaded, .missing: break
        }
    }

    /// Never one that a removed note may want back, or that is on disk already.
    private var newID: Int { (notes.map(\.id) + store.ids() + [undoable?.id ?? 0]).max()! + 1 }

    private func scheduleSave() {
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
        guard id != selectedID, let note = notes.first(where: { $0.id == id }) else { return }
        flush()
        selectedID = id
        cursor = (note.text as NSString).length
    }

    /// Opens a blank note, using one that is already there.
    func add() {
        if let blank = notes.first(where: { $0.state == .loaded && $0.text.isEmpty }) { return select(blank.id) }
        flush()
        let note = Note(id: newID, state: .loaded)
        notes.append(note)
        selectedID = note.id
        cursor = 0
    }

    /// Opens the note that starts with this heading or one of the known ones, or a new one with the heading in it.
    func open(heading: String, known: [String] = []) {
        for title in (known + [heading]).map({ Note(id: 0, text: $0).title }) {
            if let note = notes.first(where: { $0.state == .loaded && $0.title == title }) { return select(note.id) }
        }
        add()
        text = heading + "\n"
        cursor = (text as NSString).length
    }

    /// Puts the cursor at the end of the note, ready to type. The view may still be on its way.
    func takeKeyboard() async {
        for _ in 0..<20 {
            if let editor, let window = editor.window, editor.string == text {
                window.makeKey()
                window.makeFirstResponder(editor)
                return editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    /// Empties the only note, or removes this one when there are more.
    func clear() {
        guard loadState == .loaded, canClear else { return }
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

    func undoClear() {
        guard var restored = undoable else { return }
        undoable = nil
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
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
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
        notes = [
            Note(id: 1, text: "Design review at 2:30\n- [x] Check dark contrast on tiles\n- [ ] Test daylight saving in Clocks\n- [ ] Send the new build to Maya\nTickets 3 * 48 + 12 =", state: .loaded),
            Note(id: 2, text: "Groceries\n- [ ] Oat milk\n- [ ] Lemons", state: .loaded),
            Note(id: 3, text: "Ideas for the talk in March", state: .loaded),
        ]
        selectedID = 1
        cursor = 0
    }
}
