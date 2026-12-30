import Foundation

/// Notes, scripts, the shelf and the clipboard history live here, so closing this one folder to other accounts covers them all.
enum AppFolder {
    static func makePrivate(_ folder: URL = NoteStore.defaultDirectory) {
        let owner: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: owner)
        // Creating it changes nothing when it is already there.
        try? FileManager.default.setAttributes(owner, ofItemAtPath: folder.path)
    }

    /// Which jpy used the folder last. Missing before there was a second version. A later jpy that changes a file can ask it what to expect.
    static func lastVersion(_ folder: URL = NoteStore.defaultDirectory) -> AppVersion? {
        (try? String(contentsOf: folder.appending(path: versionFile), encoding: .utf8)).flatMap(AppVersion.init)
    }

    /// An older jpy leaves out what it does not know when it saves. So before it starts, it copies what the newer one wrote into a folder beside it.
    /// Copies have their own version, and files on the shelf are not rewritten, so both stay out.
    static func keepBeforeOlder(than version: AppVersion?, in folder: URL = NoteStore.defaultDirectory, preferences: Data?) {
        guard let version else { return }
        let last = lastVersion(folder), files = FileManager.default
        guard last != version else { return }
        if let last, last > version {
            let name = "Before going back from \(last)"
            let kept = (1...).lazy.map { folder.appending(path: $0 == 1 ? name : "\(name) \($0)") }.first { !files.fileExists(atPath: $0.path) }!
            // Under another name until it is complete.
            let draft = folder.appending(path: ".kept-\(UUID().uuidString)")
            do {
                try files.createDirectory(at: draft, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                for url in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where isRewritten(url) {
                    try files.copyItem(at: url, to: draft.appending(path: url.lastPathComponent))
                }
                try preferences?.write(to: draft.appending(path: "preferences.json"))
                try files.moveItem(at: draft, to: kept)
            } catch {
                // Tried again at the next start, since the version stays as it is.
                try? files.removeItem(at: draft)
                return
            }
        }
        write(version, in: folder)
    }

    private static let versionFile = "last-version.txt"

    private static func isRewritten(_ url: URL) -> Bool {
        url.lastPathComponent == "notes" || ["json", "txt"].contains(url.pathExtension) && url.lastPathComponent != versionFile
    }

    private static func write(_ version: AppVersion, in folder: URL) {
        try? Data("\(version)".utf8).write(to: folder.appending(path: versionFile), options: .atomic)
    }
}
