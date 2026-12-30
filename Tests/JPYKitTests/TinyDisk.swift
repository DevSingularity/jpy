import Foundation

/// A disk of 3 MB that a test can fill. It leaves when the test ends, also when the test process dies: closing the pipe is the signal.
final class TinyDisk {
    let folder: URL
    private let helper = Process()
    private let input = Pipe()
    private var filler: URL { folder.appending(path: "filler") }

    init() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "jpy-disk-\(UUID().uuidString)")
        folder = root.appending(path: "disk")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output = Pipe()
        helper.executableURL = URL(filePath: "/bin/sh")
        helper.arguments = ["-c", """
            trap '' INT TERM HUP
            hdiutil create -quiet -size 3m -fs HFS+ -volname jpytest -layout NONE "$1/disk.dmg" &&
              hdiutil attach -quiet -nobrowse -noverify -mountpoint "$1/disk" "$1/disk.dmg" && echo ready || echo failed
            cat >/dev/null
            hdiutil detach -quiet -force "$1/disk"
            rm -f "$1/disk.dmg"
            rmdir "$1/disk" "$1"
            """, "sh", root.path]
        helper.standardInput = input
        helper.standardOutput = output
        helper.standardError = FileHandle.nullDevice
        try helper.run()
        guard String(decoding: output.fileHandleForReading.availableData, as: UTF8.self).hasPrefix("ready") else { throw CocoaError(.fileWriteUnknown) }
    }

    deinit {
        try? input.fileHandleForWriting.close()
        helper.waitUntilExit()
    }

    func fill() throws {
        guard FileManager.default.createFile(atPath: filler.path, contents: nil) else { return }
        let file = try FileHandle(forWritingTo: filler)
        defer { try? file.close() }
        for size in [65_536, 512] { while (try? file.write(contentsOf: Data(count: size))) != nil {} }
    }

    func makeRoom() throws { try FileManager.default.removeItem(at: filler) }

    func makeRoom(bytes: UInt64) throws {
        let file = try FileHandle(forWritingTo: filler)
        defer { try? file.close() }
        try file.truncate(atOffset: file.seekToEnd() - bytes)
    }
}
