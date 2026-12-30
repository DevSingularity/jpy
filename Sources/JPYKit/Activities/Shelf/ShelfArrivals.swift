import CoreServices
import Foundation

/// Finder says yes to a drop before it asks about a file with the same name. Only the copy itself tells that the answer was not Stop.
@MainActor
final class ShelfArrivals {
    private var waiting: [(id: ShelfItem.ID, path: String)]
    /// Of these the shelf may have the only one, so a name is not enough.
    private let received: Set<ShelfItem.ID>
    private let folder: String
    private let onArrival: (ShelfItem.ID) -> Void
    private var stream: FSEventStreamRef?
    private var used: Set<String> = []
    /// Keeps this alive as long as the stream may call it.
    private var limit: Task<Void, Never>?

    /// Now, to look back to when a drag began.
    nonisolated static var now: FSEventStreamEventId { FSEventsGetCurrentEventId() }

    /// What the stream needs away from the main thread: the names waited for, and the way back.
    private final class Lookout: Sendable {
        let originals: [String]
        let found: @Sendable ([String]) -> Void

        init(originals: [String], found: @escaping @Sendable ([String]) -> Void) { (self.originals, self.found) = (originals, found) }
    }

    /// A build makes thousands of files a second. Read on the main thread, macOS dropped most of them, and the copy with them.
    private static let queue = DispatchQueue(label: "jpy.shelf.arrivals", qos: .utility)
    private var lookout: Unmanaged<Lookout>?

    /// Looks at names and sizes only, never into files, so macOS has nothing to ask permission for.
    init(of files: [ShelfItem], received: Set<ShelfItem.ID>, in folder: String = "/", since start: FSEventStreamEventId, onArrival: @escaping (ShelfItem.ID) -> Void) {
        // Events name the real place, also for a file reached through a link.
        // References first: they need less proof, and a file can only stand for one item.
        waiting = (files.filter { !received.contains($0.id) } + files.filter { received.contains($0.id) }).compactMap { item in item.file.map { (item.id, Self.real($0.path)) } }
        self.received = received
        self.folder = Self.real(folder)
        self.onArrival = onArrival
        let lookout = Unmanaged.passRetained(Lookout(originals: waiting.map(\.path)) { [weak self] paths in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.appeared(paths) } }
        })
        self.lookout = lookout
        var context = FSEventStreamContext(version: 0, info: lookout.toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
        stream = FSEventStreamCreate(nil, { _, info, count, paths, flags, _ in
            guard let info else { return }
            let lookout = Unmanaged<Lookout>.fromOpaque(info).takeUnretainedValue(), paths = unsafeBitCast(paths, to: CFArray.self)
            // Only a name that could be the copy is made into text and handed on.
            let found = (0..<count).filter { ShelfArrivals.isNew(flags[$0]) }
                .map { unsafeBitCast(CFArrayGetValueAtIndex(paths, $0), to: CFString.self) as String }
                .filter { path in lookout.originals.contains { ShelfArrivals.isCopy(path, of: $0) } }
            if !found.isEmpty { lookout.found(found) }
        }, &context, [folder] as CFArray, start, 0.5, FSEventStreamCreateFlags(flags))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, Self.queue)
        FSEventStreamStart(stream)
        // Nobody answered. The items stay.
        limit = Task {
            try? await Task.sleep(for: .seconds(180))
            stop()
        }
    }

    func stop() {
        limit?.cancel()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        // After a call that may still be running there.
        if let lookout { Self.queue.async { lookout.release() } }
        lookout = nil
    }

    /// How many names reached the main thread.
    private(set) var looked = 0

    private func appeared(_ paths: [String]) {
        looked += paths.count
        for path in paths where !waiting.isEmpty && !used.contains(path) {
            guard let index = waiting.firstIndex(where: { Self.isCopy(path, of: $0.path) }) else { continue }
            used.insert(path)
            if received.contains(waiting[index].id) { follow(path) } else { onArrival(waiting.remove(at: index).id) }
        }
        if waiting.isEmpty { stop() }
    }

    /// Finder shows a copy before all of it is there, and Stop takes it away again.
    private func follow(_ path: String) {
        guard Self.isKept(String(path.dropFirst(folder == "/" ? 0 : folder.count))) else { return }
        Task {
            // A disk on the network can be slow to answer.
            while stream != nil, let size = await Task.detached(operation: { Self.size(of: path) }).value {
                if let index = waiting.firstIndex(where: { received.contains($0.id) && Self.isCopy(path, of: $0.path) && Self.size(of: $0.path) == size }) {
                    onArrival(waiting.remove(at: index).id)
                    if waiting.isEmpty { stop() }
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
            used.remove(path)
        }
    }

    /// Where people put files. What an app copies for itself can be gone tomorrow.
    nonisolated static func isKept(_ path: String) -> Bool {
        if path.hasPrefix("/private/") { return false }
        return !path.contains("/Library/") || ["/Library/Mobile Documents/", "/Library/CloudStorage/"].contains { path.contains($0) }
    }

    /// nil for a folder, whose size says nothing about what is in it.
    private nonisolated static func size(of path: String) -> Int? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return attributes?[.type] as? FileAttributeType == .typeRegular ? attributes?[.size] as? Int : nil
    }

    private static func real(_ path: String) -> String {
        let real = realpath(path, nil)
        defer { free(real) }
        return real.map { String(cString: $0) } ?? path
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
