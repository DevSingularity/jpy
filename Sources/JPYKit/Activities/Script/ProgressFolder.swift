import CoreServices
import Foundation
import Observation

/// Follows the folder other programs write to. macOS says when something in it changes, so nothing asks.
@MainActor @Observable
final class ProgressFolder {
    /// The one that began last comes first.
    private(set) var entries: [ProgramProgress] = []
    /// What jpy just learned is over, for the closed notch.
    private(set) var justOver: ProgramProgress?
    /// A moment after jpy learned of it. That can be later than the end itself, when the Mac is busy.
    @ObservationIgnored private(set) var newsEnds = Date.distantPast
    /// What ended longer ago is no news. It is only in the list.
    private static let newsAge: TimeInterval = 60
    let folder: URL
    @ObservationIgnored private(set) var isOpen = false
    @ObservationIgnored private let moment: TimeInterval
    @ObservationIgnored private var changes: FolderChanges?
    @ObservationIgnored private var next: Task<Void, Never>?

    init(folder: URL = ProgressFiles.standard, moment: TimeInterval = 6) {
        (self.folder, self.moment) = (folder, moment)
    }

    /// Makes the folder, which tells other programs that jpy wants to know. False when that is not possible.
    @discardableResult
    func open() -> Bool {
        var info = stat()
        if lstat(folder.path, &info) != 0 {
            AppFolder.makePrivate(folder)
            guard lstat(folder.path, &info) == 0 else { return false }
        }
        isOpen = info.st_mode & S_IFMT == S_IFDIR
        return isOpen
    }

    /// Takes the folder and what is in it away.
    func close() {
        rest()
        (entries, isOpen) = ([], false)
        ProgressFiles.close(folder)
    }

    func follow() {
        guard changes == nil, open() else { return }
        changes = FolderChanges(folder) { [weak self] in self?.take($0) }
    }

    /// While nobody can see it.
    func rest() {
        next?.cancel()
        (changes, next, justOver) = (nil, nil, nil)
    }

    func remove(_ entry: ProgramProgress) {
        entries.removeAll { $0.id == entry.id }
        if justOver?.id == entry.id { justOver = nil }
        ProgressFiles.remove(entry.id, in: folder)
    }

    func loadDemo(_ entries: [ProgramProgress], justOver: ProgramProgress? = nil) {
        (self.entries, self.justOver) = (entries, justOver)
    }

    /// Internal for tests.
    func take(_ read: [ProgramProgress], now: Date = .now) {
        let known = Dictionary(entries.map { ($0.id, $0) }) { $1 }
        let entries = read.map { entry in
            var entry = entry
            switch known[entry.id] {
            // Written again under the same name after it was over, so it is a new piece of work.
            case let old? where old.state != .running && entry.state == .running: entry.began = entry.saved
            // Many programs replace the file each time, and then it looks new.
            case let old?: entry.began = old.began
            case nil: break
            }
            return entry
        }.sorted { $0.began > $1.began }
        let ended = entries.first { $0.state != .running && known[$0.id]?.state ?? .running == .running && now.timeIntervalSince($0.saved) < Self.newsAge }
        if let ended { (justOver, newsEnds) = (ended, now + moment) } else if let over = justOver, let same = entries.first(where: { $0.id == over.id }), same.state == .running { justOver = nil }
        if entries != self.entries { self.entries = entries }
        wait(now)
    }

    /// Until the next one is over.
    private func wait(_ now: Date) {
        next?.cancel()
        guard changes != nil, let due = (entries.map(\.ends) + (justOver == nil ? [] : [newsEnds])).min() else { return next = nil }
        next = Task { [weak self] in
            let left = max(0.1, due.timeIntervalSince(now))
            try? await Task.sleep(for: .seconds(left), tolerance: .seconds(left / 20))
            guard !Task.isCancelled, let self else { return }
            if justOver != nil, .now >= newsEnds { justOver = nil }
            if entries.contains(where: { $0.ends <= .now }) { changes?.read() } else { wait(.now) }
        }
    }
}

/// Reads the folder now and after each change, twice a second at most, until it is let go.
private final class FolderChanges: Sendable {
    private let folder: URL
    private let queue = DispatchQueue(label: "dev.devsingularity.jpy.live", qos: .utility)
    private let onRead: @MainActor @Sendable ([ProgramProgress]) -> Void
    nonisolated(unsafe) private var stream: FSEventStreamRef?

    @MainActor init(_ folder: URL, onRead: @escaping @MainActor @Sendable ([ProgramProgress]) -> Void) {
        (self.folder, self.onRead) = (folder, onRead)
        // The stream holds only a weak hold on this, so letting go of it ends the stream.
        let hold = Unmanaged.passRetained(Hold(self))
        var context = FSEventStreamContext(version: 0, info: hold.toOpaque(), retain: nil, release: { Unmanaged<Hold>.fromOpaque($0!).release() }, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, info, _, _, _, _ in
            info.map { Unmanaged<Hold>.fromOpaque($0).takeUnretainedValue().changes?.readNow() }
        }, &context, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, queue)
            FSEventStreamStart(stream)
        } else {
            hold.release()
        }
        read()
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    func read() { queue.async { [weak self] in self?.readNow() } }

    private func readNow() {
        let entries = ProgressFiles.read(folder)
        // In the order they were read.
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.onRead(entries) } }
    }

    private final class Hold: @unchecked Sendable {
        weak var changes: FolderChanges?
        init(_ changes: FolderChanges) { self.changes = changes }
    }
}
