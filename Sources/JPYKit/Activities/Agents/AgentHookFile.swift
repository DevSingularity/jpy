import Darwin
import Foundation

/// The settings file of one tool. Written only after a backup, and only when nobody changed it meanwhile.
struct AgentHookFile: Sendable {
    enum Problem: Error, Equatable {
        case noTool, unreadable, locked, changed, notWritten

        var text: String {
            switch self {
            case .noTool: "Not found on this Mac. Start it once, then come back."
            case .unreadable: "jpy can’t read this file safely, so it leaves it alone. You can still copy the lines."
            case .locked: "This file is read-only or has a second name, so jpy leaves it alone. You can still copy the lines."
            case .changed: "The file changed at the same moment. Try again."
            case .notWritten: "The file could not be saved. Nothing was changed."
            }
        }
    }

    /// Settings are a few KB. Finding places in a much larger file would take too long.
    static let maximumSize = 512 * 1024
    let url: URL
    let hooks: AgentHooks

    func state() throws -> AgentHooks.State {
        guard let data = try read() else { return .absent }
        return try readable { try hooks.state(of: data) }
    }

    func mentionsScript() throws -> Bool {
        guard let data = try read() else { return false }
        return try readable { try hooks.isMentioned(in: data) }
    }

    /// Returns the copy of the file as it was, if there was one.
    @discardableResult
    func add(now: Date = .now) throws -> URL? {
        let old = try read()
        let new = try readable { try hooks.adding(to: old) }
        guard new != old else { return nil }
        return try save(new, over: old, now: now)
    }

    /// Returns a copy only when more than jpy's lines changed since they went in. Otherwise the file is as it was, and no copy is left.
    @discardableResult
    func remove(now: Date = .now) throws -> URL? {
        guard let old = try read() else { return nil }
        let new = try readable { try hooks.removing(from: old) }
        guard new != old else { return nil }
        let isRestored = new == nil || copies.contains { copy in
            (try? Data(contentsOf: copy)).flatMap { try? hooks.removing(from: $0) } == new
        }
        // A link has to lead somewhere, so its file stays.
        let copy = try save(new ?? (isLink ? Data("{}\n".utf8) : nil), over: old, now: now)
        guard isRestored else { return copy }
        copies.forEach { unlink($0.path) }
        return nil
    }

    private func read() throws -> Data? {
        let manager = FileManager.default
        guard manager.fileExists(atPath: url.deletingLastPathComponent().path) else { throw Problem.noTool }
        guard manager.fileExists(atPath: url.path) else { return nil }
        guard let info = AgentLogInfo(url: target), info.size <= Self.maximumSize,
              let data = try? Data(contentsOf: target) else { throw Problem.unreadable }
        return data
    }

    /// Settings are often a link into a folder of dotfiles. The link stays, its target changes.
    private var target: URL { url.resolvingSymlinksInPath() }
    private var isLink: Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil }

    private func readable<T>(_ work: () throws -> T) throws -> T {
        do { return try work() } catch { throw Problem.unreadable }
    }

    // MARK: Copies

    /// Only names jpy gives.
    private var copies: [URL] {
        let prefix = "\(url.lastPathComponent).before-jpy-", folder = url.deletingLastPathComponent()
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix(prefix) && $0.dropFirst(prefix.count).wholeMatch(of: #/\d{8}-\d{6}/#) != nil }
            .map { folder.appending(path: $0) }
    }

    private static func stamp(_ date: Date) -> String {
        date.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                 locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    private func save(_ new: Data?, over old: Data?, now: Date) throws -> URL? {
        var copy: URL?
        if let old {
            // Swapping the file would unlock it, or cut it off from its other name.
            var info = stat()
            guard stat(target.path, &info) == 0, info.st_nlink == 1, access(target.path, W_OK) == 0 else { throw Problem.locked }
            // Two changes can fall into the same second, and a copy never replaces another one.
            let places = (0..<5).map { URL(fileURLWithPath: "\(url.path).before-jpy-\(Self.stamp(now + Double($0)))") }
            // Settings can hold keys, so nobody else may read the copy.
            guard let place = places.first(where: { !FileManager.default.fileExists(atPath: $0.path) }),
                  write(old, to: place, mode: 0o600) else { throw Problem.notWritten }
            copy = place
        }
        do { try replace(old, with: new) } catch {
            if let copy { unlink(copy.path) }
            throw error
        }
        // One copy is enough. More would only spread what is in the file.
        for older in copies where older.lastPathComponent != copy?.lastPathComponent { unlink(older.path) }
        return copy
    }

    // MARK: Writing

    /// Swaps the files in one step and then looks at what came out, so a change made at the same moment is put back, not lost.
    func replace(_ old: Data?, with new: Data?) throws {
        let target = target, draft = target.deletingLastPathComponent().appending(path: ".jpy-\(UUID().uuidString)")
        defer { unlink(draft.path) }
        guard let old else {
            guard let new, write(new, to: draft, mode: 0o600) else { throw Problem.notWritten }
            guard renamex_np(draft.path, target.path, UInt32(RENAME_EXCL)) == 0 else { throw errno == EEXIST ? Problem.changed : .notWritten }
            return
        }
        guard (try? Data(contentsOf: target)) == old else { throw Problem.changed }
        let mode = (try? FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int) ?? 0o600
        guard let new else { return try takeAway(target, to: draft, expecting: old) }
        guard write(new, to: draft, mode: mode) else { throw Problem.notWritten }
        copyfile(target.path, draft.path, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_XATTR))
        try exchange(draft, target, expecting: old)
    }

    /// Moves it aside first, so a change made at the same moment can go back.
    func takeAway(_ target: URL, to draft: URL, expecting old: Data) throws {
        guard renamex_np(target.path, draft.path, UInt32(RENAME_EXCL)) == 0 else { throw Problem.notWritten }
        guard (try? Data(contentsOf: draft)) != old else { return }
        _ = renamex_np(draft.path, target.path, UInt32(RENAME_EXCL))
        throw Problem.changed
    }

    func exchange(_ draft: URL, _ target: URL, expecting old: Data) throws {
        guard renamex_np(draft.path, target.path, UInt32(RENAME_SWAP)) == 0 else { throw Problem.notWritten }
        guard (try? Data(contentsOf: draft)) != old else { return }
        _ = renamex_np(draft.path, target.path, UInt32(RENAME_SWAP))
        throw Problem.changed
    }

    /// Never writes over a file that is there.
    private func write(_ data: Data, to place: URL, mode: Int) -> Bool {
        let file = open(place.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { return false }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        return (try? handle.write(contentsOf: data)) != nil && fchmod(file, mode_t(mode)) == 0 && (try? handle.synchronize()) != nil
    }
}
