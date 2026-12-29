import Foundation

enum ShelfZip {
    struct Failure: Error {}

    static func name(for files: [URL]) -> String {
        files.count == 1 ? files[0].deletingPathExtension().lastPathComponent + ".zip" : "Archive.zip"
    }

    /// "a.txt", "a.txt" becomes "a.txt", "a 2.txt", so two files with one name both survive.
    static func uniqueNames(_ names: [String]) -> [String] {
        var used = Set<String>()
        return names.map { name in
            let base = (name as NSString).deletingPathExtension, type = (name as NSString).pathExtension
            var candidate = name, number = 2
            // Most disks ignore case.
            while !used.insert(candidate.lowercased()).inserted {
                candidate = "\(base) \(number)" + (type.isEmpty ? "" : ".\(type)")
                number += 1
            }
            return candidate
        }
    }

    /// Slow. Call off the main thread. The originals are copied first and never touched.
    static func archive(_ files: [URL], into slot: URL) throws -> URL {
        let staging = slot.appending(path: ".staging", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        for (file, name) in zip(files, uniqueNames(files.map(\.lastPathComponent))) {
            try FileManager.default.copyItem(at: file, to: staging.appending(path: name))
        }
        let output = slot.appending(path: name(for: files))
        let ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        // Hidden attributes can name the address a file came from.
        ditto.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--noqtn", staging.path, output.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw Failure() }
        return output
    }
}
