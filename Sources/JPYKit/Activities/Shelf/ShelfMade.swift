import Foundation

/// What the shelf makes: new pictures and zips. They belong to the person, so they go where they can be found, and jpy never deletes them.
enum ShelfMade {
    static let folder = URL.picturesDirectory.appending(path: "jpy", directoryHint: .isDirectory)

    static func save(_ data: Data, named base: String, type: String, in folder: URL) throws -> URL {
        try place(named: base, type: type, in: folder) { try data.writeNew(to: $0) }
    }

    /// Never replaces a file: the second "a.png" becomes "a 2.png". `put` must fail when the file is already there.
    static func place(named base: String, type: String, in folder: URL, _ put: (URL) throws -> Void) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var base = base
        // Disks take 255 bytes, with the number and the type.
        while base.utf8.count > 240 { base.removeLast() }
        for number in 1...9999 {
            let url = folder.appending(path: base + (number == 1 ? "" : " \(number)") + ".\(type)")
            do {
                try put(url)
                return url
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}

extension Data {
    /// Never replaces a file. On a full disk macOS leaves the half it could write, which would look like a whole one.
    func writeNew(to url: URL) throws {
        do { try write(to: url, options: .withoutOverwriting) } catch {
            if (error as? CocoaError)?.code != .fileWriteFileExists { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }
}
