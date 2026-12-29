import AppKit
import Foundation
import Observation

@MainActor @Observable
final class NotesModel: ActivityModel {
    let preferences: Preferences
    enum LoadState: Equatable {
        case notLoaded
        case loaded
        case unreadable(String)
    }

    var text = "" {
        didSet {
            guard !isApplyingLoad, text != oldValue else { return }
            if !text.isEmpty { clearedUndoText = nil }
            scheduleSave()
        }
    }

    private(set) var loadState: LoadState = .notLoaded
    private(set) var saveError: String?
    private(set) var clearedUndoText: String?
    private(set) var justCopied = false
    private(set) var hasPendingSave = false

    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let notificationCenter: NotificationCenter
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isApplyingLoad = false
    @ObservationIgnored private var lastSavedText = ""
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?
    @ObservationIgnored private var isHoldingFocus = false

    init(preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.store = NoteStore(directory: NoteStore.defaultDirectory)
        self.debounce = .milliseconds(450)
        self.notificationCenter = .default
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

    var wordCount: Int { NoteStats.wordCount(text) }

    var wordCountText: String { NoteStats.wordCountLabel(wordCount) }

    var canClear: Bool { !text.isEmpty }

    var canUndoClear: Bool { clearedUndoText != nil && text.isEmpty }

    var canCopy: Bool { !text.isEmpty }

    var isUnreadable: Bool {
        if case .unreadable = loadState { return true }
        return false
    }

    var fileURL: URL { store.fileURL }

    func start() {
        guard !isDemo else { return }
        if terminationObserver == nil {
            terminationObserver = notificationCenter.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.flush() }
            }
        }
        if loadState == .notLoaded {
            loadFromDisk()
        }
    }

    func setVisible(_ visible: Bool) {
        if !visible {
            flush()
        }
    }

    func stop() {
        flush()
        if let observer = terminationObserver {
            notificationCenter.removeObserver(observer)
            terminationObserver = nil
        }
    }

    func retryLoad() {
        guard !isDemo else { return }
        loadFromDisk()
    }

    func flush() {
        saveTask?.cancel()
        saveTask = nil
        hasPendingSave = false
        guard !isDemo, loadState == .loaded, text != lastSavedText else { return }
        do {
            try store.save(text)
            lastSavedText = text
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    func clear() {
        guard !text.isEmpty else { return }
        let previous = text
        text = ""
        clearedUndoText = previous
    }

    func undoClear() {
        guard let previous = clearedUndoText, text.isEmpty else { return }
        clearedUndoText = nil
        text = previous
    }

    func copyAll(to pasteboard: NSPasteboard = .general) {
        guard !text.isEmpty else { return }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.addTypes([Paster.ownType], owner: nil)
        pasteboard.setData(Data(), forType: Paster.ownType)
        justCopied = true
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled, let self else { return }
            self.justCopied = false
        }
    }

    func setFocused(_ focused: Bool, state: NotchState) {
        guard focused != isHoldingFocus else { return }
        isHoldingFocus = focused
        state.holds = max(0, state.holds + (focused ? 1 : -1))
    }

    func loadDemo() {
        isDemo = true
        saveTask?.cancel()
        saveTask = nil
        hasPendingSave = false
        saveError = nil
        clearedUndoText = nil
        loadState = .loaded
        applyLoadedText("Design review at 2:30\n- Check dark contrast on tiles\n- Test DST transition in Clocks\n- Send updated build link to Maya")
    }

    private func loadFromDisk() {
        switch store.load() {
        case .missing:
            loadState = .loaded
            lastSavedText = ""
            saveError = nil
            applyLoadedText("")
        case .loaded(let content):
            loadState = .loaded
            lastSavedText = content
            saveError = nil
            applyLoadedText(content)
        case .unreadable(let message):
            loadState = .unreadable(message)
            saveError = nil
        }
    }

    private func applyLoadedText(_ content: String) {
        isApplyingLoad = true
        text = content
        isApplyingLoad = false
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = nil
        guard !isDemo, loadState == .loaded else {
            hasPendingSave = false
            return
        }
        guard text != lastSavedText else {
            hasPendingSave = false
            return
        }
        hasPendingSave = true
        let delay = debounce
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.flush()
        }
    }
}
