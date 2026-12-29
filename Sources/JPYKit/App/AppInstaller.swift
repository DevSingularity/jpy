import Foundation

/// Copies jpy into Applications. The copy that is open now is never touched.
struct AppInstaller {
    enum Plan: Equatable {
        case copy
        case replace(AppVersion)
        /// The one there is the same or newer, or its version is unknown.
        case openInstalled(AppVersion?)
        /// Something else has the name.
        case blocked
    }

    var source: URL
    var applications = URL(filePath: "/Applications", directoryHint: .isDirectory)
    var moveToTrash: (URL) throws -> URL? = { url in
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        return result as URL?
    }

    var target: URL { applications.appending(path: "jpy.app", directoryHint: .isDirectory) }

    /// macOS runs a downloaded app from a hidden random folder until someone moves it. A disk image is read only.
    static func isTemporary(_ bundle: URL) -> Bool {
        guard bundle.pathExtension == "app" else { return false }
        return bundle.path.contains("/AppTranslocation/")
            || (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
    }

    var plan: Plan {
        guard (try? target.checkResourceIsReachable()) == true else { return .copy }
        let (mine, installed) = (Self.info(source), Self.info(target))
        guard installed.id != nil, installed.id == mine.id else { return .blocked }
        guard let new = mine.version, let old = installed.version, old < new else { return .openInstalled(installed.version) }
        return .replace(old)
    }

    /// Does what the person agreed to. If things changed since they were asked, nothing happens.
    func install(_ agreed: Plan) throws {
        guard plan == agreed else { throw CocoaError(.fileWriteFileExists) }
        let files = FileManager.default
        // Complete before anything old moves, so a full disk or a pulled out image costs nothing.
        let fresh = applications.appending(path: ".jpy-\(UUID().uuidString).app", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: fresh) }
        try files.copyItem(at: source, to: fresh)
        Self.clearQuarantine(fresh)

        guard case .replace = agreed else { return try files.moveItem(at: fresh, to: target) }
        let old = try moveToTrash(target)
        do {
            try files.moveItem(at: fresh, to: target)
        } catch {
            if let old { try? files.moveItem(at: old, to: target) }
            throw error
        }
    }

    /// This very app was already allowed to open. With the mark still on it, macOS would refuse the copy all over again.
    private static func clearQuarantine(_ app: URL) {
        let inside = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in [app] + inside { removexattr(file.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    /// Read from disk each time, because `Bundle` remembers what it saw first.
    private static func info(_ app: URL) -> (id: String?, version: AppVersion?) {
        let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist"))
        let plist = data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        return (plist?["CFBundleIdentifier"] as? String, (plist?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init))
    }
}
