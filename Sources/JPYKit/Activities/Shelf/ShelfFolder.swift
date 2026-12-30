import Foundation

/// Files that exist only because of the shelf: promises from Photos and Mail, archives and camera pictures.
/// Each arrives in a folder of its own, so equal names never collide.
/// Any of them may be the only copy, so one is deleted only with proof that nobody wants it. The proof is noted on its slot, where it needs no list.
struct ShelfFolder {
    /// A file here, or a whole slot without a name.
    struct Place: Hashable {
        var slot: String
        var name: String?
    }

    /// Set until the first file of a slot is whole.
    private static let arriving = "dev.devsingularity.jpy.arriving"
    /// The names of files the person took off the shelf.
    private static let removed = "dev.devsingularity.jpy.removed"

    let url: URL

    func makeSlot() throws -> URL {
        let slot = url.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: slot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        note(Data(), as: Self.arriving, on: slot)
        return slot
    }

    /// Where a file is in here, or nil when it belongs to someone else. A link counts as itself, not as the file it leads to.
    func place(of path: String) -> Place? {
        let file = URL(fileURLWithPath: path)
        let root = url.resolvingSymlinksInPath().path + "/", real = file.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: file.lastPathComponent).path
        guard real.hasPrefix(root) else { return nil }
        let parts = real.dropFirst(root.count).split(separator: "/").map(String.init)
        return parts.first.map { Place(slot: $0, name: parts.dropFirst().first) }
    }

    func url(of place: Place) -> URL {
        let slot = url.appending(path: place.slot)
        return place.name.map { slot.appending(path: $0) } ?? slot
    }

    /// Where a received file is now, when this folder was somewhere else as its path was noted. nil when nothing changed.
    func current(_ path: String) -> String? {
        guard place(of: path) == nil, let folder = path.range(of: "/\(url.lastPathComponent)/", options: .backwards) else { return nil }
        let file = url.appending(path: path[folder.upperBound...])
        guard place(of: file.path).flatMap({ UUID(uuidString: $0.slot) }) != nil, FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file.path
    }

    // MARK: Clearing up

    /// What an earlier jpy left here. `leftover` is proven, and nobody knows about `lost`. Call it before anything new arrives.
    func unlisted(besides listed: Set<Place>) -> (leftover: Set<Place>, lost: Set<Place>) {
        var leftover: Set<Place> = [], lost: Set<Place> = []
        for slot in ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter({ UUID(uuidString: $0) != nil && !listed.contains(Place(slot: $0)) }) {
            let folder = url.appending(path: slot)
            // One that cannot be read is left alone.
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { continue }
            let files = names.filter { $0 != ".DS_Store" }.map { Place(slot: slot, name: $0) }, known = files.contains(where: listed.contains)
            if files.isEmpty || !known && read(Self.arriving, on: folder) != nil {
                leftover.insert(Place(slot: slot))
                continue
            }
            let removed = Set(read(Self.removed, on: folder).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
            for file in files where !listed.contains(file) {
                if removed.contains(file.name ?? "") { leftover.insert(file) } else { lost.insert(file) }
            }
        }
        return (leftover, lost)
    }

    /// The first file is whole, so from now on something in the slot may be the only copy.
    func arrived(in slot: String) { removexattr(url.appending(path: slot).path, Self.arriving, XATTR_NOFOLLOW) }

    /// A disk without room may refuse this. Then the file comes back at the next start, which is better than the other way round.
    func noteRemoved(_ names: [String], in slot: String) {
        let folder = url.appending(path: slot)
        guard !names.isEmpty, let data = try? JSONEncoder().encode(names.sorted()) else {
            removexattr(folder.path, Self.removed, XATTR_NOFOLLOW)
            return
        }
        note(data, as: Self.removed, on: folder)
    }

    /// Takes the slot along with its last file.
    func delete(_ place: Place) {
        try? FileManager.default.removeItem(at: url(of: place))
        guard place.name != nil else { return }
        let slot = url.appending(path: place.slot)
        if let names = try? FileManager.default.contentsOfDirectory(atPath: slot.path), names.allSatisfy({ $0 == ".DS_Store" }) {
            try? FileManager.default.removeItem(at: slot)
        }
    }

    private func note(_ data: Data, as name: String, on folder: URL) {
        _ = data.withUnsafeBytes { setxattr(folder.path, name, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
    }

    private func read(_ name: String, on folder: URL) -> Data? {
        let size = getxattr(folder.path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { return nil }
        var data = Data(count: size)
        let count = data.withUnsafeMutableBytes { getxattr(folder.path, name, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        return count == size ? data : nil
    }
}
