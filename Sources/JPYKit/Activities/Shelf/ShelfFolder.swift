import Foundation

/// Files that exist only because of the shelf: promises from Photos and Mail, archives and camera pictures.
/// Each arrives in a folder of its own, so equal names never collide and clearing up is one delete.
struct ShelfFolder {
    let url: URL

    func makeSlot() throws -> URL {
        let slot = url.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: slot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return slot
    }

    /// The slot a file sits in, or nil when the file belongs to someone else.
    func slot(of path: String) -> String? {
        let root = url.resolvingSymlinksInPath().path + "/"
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        guard file.hasPrefix(root) else { return nil }
        return file.dropFirst(root.count).split(separator: "/").first.map(String.init)
    }

    /// Where a received file is now, when this folder was somewhere else as its path was noted. nil when nothing changed.
    func current(_ path: String) -> String? {
        guard slot(of: path) == nil, let folder = path.range(of: "/\(url.lastPathComponent)/", options: .backwards) else { return nil }
        let file = url.appending(path: path[folder.upperBound...])
        guard slot(of: file.path).flatMap(UUID.init) != nil, FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file.path
    }

    /// Deletes every slot nothing refers to.
    func sweep(keeping slots: Set<String>) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        where UUID(uuidString: name) != nil && !slots.contains(name) {
            try? FileManager.default.removeItem(at: url.appending(path: name))
        }
    }
}
