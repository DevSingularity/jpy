import Foundation

enum ShelfZip {
    struct Failure: Error {}

    static func name(for files: [URL]) -> String {
        guard files.count == 1 else { return "Archive" }
        // "jpy v1.2" is a whole name when it is a folder.
        let isFolder = (try? files[0].resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        return (isFolder ? files[0] : files[0].deletingPathExtension()).lastPathComponent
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
    static func archive(_ files: [URL], in folder: URL) throws -> URL {
        let work = FileManager.default.temporaryDirectory.appending(path: "jpy-zip-\(UUID().uuidString)", directoryHint: .isDirectory)
        let staging = work.appending(path: "files", directoryHint: .isDirectory), output = work.appending(path: "out.zip")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        for (file, name) in zip(files, uniqueNames(files.map(\.lastPathComponent))) {
            try FileManager.default.copyItem(at: file, to: staging.appending(path: name))
        }
        let ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        // Hidden attributes can name the address a file came from.
        ditto.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--noqtn", staging.path, output.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw Failure() }
        return try ShelfMade.place(named: name(for: files), type: "zip", in: folder) { try FileManager.default.moveItem(at: output, to: $0) }
    }
}
