import Foundation

/// Hears from macOS when something in a folder changes. Only while notes are on screen.
final class NoteWatcher: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let onChange: @Sendable () -> Void

    init(_ folder: URL, onChange: @escaping @Sendable () -> Void) {
        presentedItemURL = folder
        self.onChange = onChange
        super.init()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
        NSFileCoordinator.addFilePresenter(self)
    }

    /// macOS keeps it until this is called.
    func stop() { NSFileCoordinator.removeFilePresenter(self) }

    func presentedItemDidChange() { onChange() }
    func presentedSubitemDidAppear(at url: URL) { heard(url) }
    func presentedSubitemDidChange(at url: URL) { heard(url) }
    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) { heard(newURL) }

    /// Obsidian writes to its own files in the vault all the time.
    private func heard(_ url: URL) { if NoteFolder.isNote(url.lastPathComponent) { onChange() } }
}
