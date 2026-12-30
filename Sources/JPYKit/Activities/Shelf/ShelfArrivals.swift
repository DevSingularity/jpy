import CoreServices
import Foundation

/// Finder says yes to a drop before it asks about a file with the same name. Only the copy itself tells that the answer was not Stop.
@MainActor
final class ShelfArrivals {
    private var waiting: [(id: ShelfItem.ID, path: String)]
    private let onArrival: (ShelfItem.ID) -> Void
    private var stream: FSEventStreamRef?
    private var used: Set<String> = []
    /// Keeps this alive as long as the stream may call it.
    private var limit: Task<Void, Never>?

    /// Now, to look back to when a drag began.
    nonisolated static var now: FSEventStreamEventId { FSEventsGetCurrentEventId() }

    /// Looks at names only, never at files, so macOS has nothing to ask permission for.
    init(of files: [ShelfItem], in folder: String = "/", since start: FSEventStreamEventId, onArrival: @escaping (ShelfItem.ID) -> Void) {
        // Events name the real place, also for a file reached through a link.
        waiting = files.compactMap { item in
            guard let path = item.file?.path else { return nil }
            let real = realpath(path, nil)
            defer { free(real) }
            return (item.id, real.map { String(cString: $0) } ?? path)
        }
        self.onArrival = onArrival
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
        stream = FSEventStreamCreate(nil, { _, info, _, paths, flags, _ in
            guard let info, let paths = unsafeBitCast(paths, to: CFArray.self) as? [String] else { return }
            let appeared = paths.enumerated().filter { ShelfArrivals.isNew(flags[$0.offset]) }.map(\.element)
            guard !appeared.isEmpty else { return }
            let arrivals = Unmanaged<ShelfArrivals>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { arrivals.appeared(appeared) }
        }, &context, [folder] as CFArray, start, 0.5, FSEventStreamCreateFlags(flags))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        // Nobody answered. The items stay.
        limit = Task {
            try? await Task.sleep(for: .seconds(180))
            stop()
        }
    }

    func stop() {
        limit?.cancel()
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    private func appeared(_ paths: [String]) {
        for path in paths where !waiting.isEmpty && !used.contains(path) {
            guard let index = waiting.firstIndex(where: { Self.isCopy(path, of: $0.path) }) else { continue }
            used.insert(path)
            onArrival(waiting.remove(at: index).id)
        }
        if waiting.isEmpty { stop() }
    }

    /// Finder makes a copy under its own name. A renamed one was there before, such as the older file somebody puts in the Trash after Stop.
    private nonisolated static func isNew(_ flags: FSEventStreamEventFlags) -> Bool {
        Int(flags) & (kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed) == kFSEventStreamEventFlagItemCreated
    }

    /// The same name elsewhere, or with something added, as in "Report 2.pdf" and "Report copy.pdf".
    nonisolated static func isCopy(_ path: String, of original: String) -> Bool {
        guard path != original else { return false }
        let new = (path as NSString).lastPathComponent as NSString, old = (original as NSString).lastPathComponent as NSString
        if new.compare(old as String, options: .caseInsensitive) == .orderedSame { return true }
        return new.pathExtension.lowercased() == old.pathExtension.lowercased() && new.deletingPathExtension.hasPrefix(old.deletingPathExtension + " ")
    }
}
