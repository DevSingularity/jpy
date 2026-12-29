import AppKit
import Observation

/// The scripts in memory, saved shortly after each change.
@MainActor @Observable
final class ScriptArchive {
    var library = ScriptLibrary() { didSet { if library != oldValue { scheduleSave() } } }
    /// Set when saved scripts exist but cannot be read. Nothing is written until they can.
    private(set) var loadFailure: String?
    private(set) var saveFailure: String?

    @ObservationIgnored private let store: ScriptStore
    @ObservationIgnored private var saved: ScriptLibrary?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var isDemo = false

    init(directory: URL) { store = ScriptStore(directory: directory) }

    func loadIfNeeded() { if saved == nil { load() } }

    func load() {
        guard !isDemo else { return }
        do {
            var library = try store.load() ?? ScriptLibrary()
            // Written while the file could not be read, so they are not in it.
            let written = saved == nil ? self.library.scripts.filter { !$0.isBlank } : []
            saved = library
            loadFailure = nil
            written.forEach { library.add($0) }
            self.library = library
        } catch {
            loadFailure = error.localizedDescription
        }
    }

    func flush() {
        saving?.cancel()
        guard let saved, library != saved else { return }
        do {
            try store.save(library)
            self.saved = library
            saveFailure = nil
        } catch {
            saveFailure = error.localizedDescription
        }
    }

    func loadDemo(_ library: ScriptLibrary) {
        isDemo = true
        self.library = library
    }

    private func scheduleSave() {
        saving?.cancel()
        guard let saved, library != saved else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { self?.flush() }
        }
    }
}
