import Foundation

/// Tells when a file that was dragged out leaves its place. Finder can move it a while after the drop, once it has asked about a file with the same name.
@MainActor
final class ShelfDepartures {
    private var sources: [ShelfItem.ID: any DispatchSourceFileSystemObject] = [:]
    private let onLeave: (ShelfItem.ID) -> Void

    init(onLeave: @escaping (ShelfItem.ID) -> Void) { self.onLeave = onLeave }

    /// The ones of an earlier drag are still watched, because its question can still be open.
    func watch(_ items: [ShelfItem]) {
        let files = items.compactMap { item in item.file.map { (id: item.id, path: $0.path) } }
        let new = files.compactMap { file in watch(file.path, as: file.id) }
        Task { [weak self] in
            // Nobody answered. The files stay where they are.
            try? await Task.sleep(for: .seconds(180))
            for source in new { source.cancel() }
            self?.forgetCancelled()
        }
    }

    private func watch(_ path: String, as id: ShelfItem.ID) -> (any DispatchSourceFileSystemObject)? {
        sources.removeValue(forKey: id)?.cancel()
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else {
            // Gone before the drag was over.
            onLeave(id)
            return nil
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.sources.removeValue(forKey: id)?.cancel()
                self?.onLeave(id)
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.activate()
        sources[id] = source
        return source
    }

    private func forgetCancelled() { sources = sources.filter { !$0.value.isCancelled } }

    func stop() {
        sources.values.forEach { $0.cancel() }
        sources = [:]
    }
}
