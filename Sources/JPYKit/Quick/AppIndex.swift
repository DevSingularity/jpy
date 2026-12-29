import Foundation

/// Finds installed apps. Touches the disk, so call it off the main thread.
enum AppIndex {
    static let folders = ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
    static let extras = ["/System/Library/CoreServices/Finder.app"]

    static func scan(folders: [String] = folders, extras: [String] = extras) -> [AppEntry] {
        var seen: Set<String> = []
        return (folders.flatMap { apps(in: $0, depth: 2) } + extras.compactMap(entry))
            .filter { seen.insert($0.path).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Vendors such as Adobe keep their apps one or two folders down.
    private static func apps(in folder: String, depth: Int) -> [AppEntry] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { !$0.hasPrefix(".") }.flatMap { name -> [AppEntry] in
            let path = folder + "/" + name
            if name.hasSuffix(".app") { return entry(path).map { [$0] } ?? [] }
            guard depth > 0, (name as NSString).pathExtension.isEmpty else { return [] }
            return apps(in: path, depth: depth - 1)
        }
    }

    private static func entry(_ path: String) -> AppEntry? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let shown = FileManager.default.displayName(atPath: path)
        let plist = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")
        return AppEntry(name: shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown, path: path,
                        version: plist?["CFBundleShortVersionString"] as? String)
    }
}
