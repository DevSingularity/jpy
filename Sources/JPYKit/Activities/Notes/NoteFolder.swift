import Foundation

/// A text file as it is on disk right now. Reading this does not open it.
struct NoteFile: Equatable, Sendable {
    /// Another one means that somebody wrote to the file.
    struct Stamp: Equatable, Sendable {
        let seconds: Int, nanoseconds: Int, size: Int64
    }

    let url: URL
    var stamp: Stamp
    /// Stays when the file gets another name.
    let number: UInt64
    /// Listed, but its words are still in the cloud. Opening it would wait for them.
    let isInCloud: Bool

    /// nil when nothing is there, or something else than a file. A link is something else, because it can lead anywhere.
    init?(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        self.url = url
        stamp = Stamp(seconds: info.st_mtimespec.tv_sec, nanoseconds: info.st_mtimespec.tv_nsec, size: info.st_size)
        number = info.st_ino
        isInCloud = info.st_flags & UInt32(SF_DATALESS) != 0
    }

    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// A folder somebody chose for their notes, such as an Obsidian vault. Other programs write there too, so nothing here trusts what it saw a moment ago.
struct NoteFolder: Sendable {
    /// A vault can hold thousands. The ones changed last are enough for a list.
    static let limit = 200
    static let sizeLimit: Int64 = 500_000

    enum Reading: Equatable {
        case text(String, NoteFile), missing, inCloud(NoteFile)
        /// Nothing jpy could show or write, now or later.
        case refused(String)
        case unreadable(String)
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    let url: URL
    var trash: @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    var name: String { FileManager.default.displayName(atPath: url.path) }

    // MARK: Reading

    static func isNote(_ name: String) -> Bool {
        guard !name.hasPrefix(".") else { return false }
        let name = name.lowercased()
        return name.hasSuffix(".md") || name.hasSuffix(".txt")
    }

    /// Directly in the folder, the last changed first.
    func list(limit: Int = Self.limit) throws -> [NoteFile] {
        let path = url.path + "/"
        // Only the few that are listed become files, because making thousands of addresses takes longer than asking for their dates.
        let dated = try FileManager.default.contentsOfDirectory(atPath: url.path).filter(Self.isNote).map { name in
            var info = stat()
            return (name: name, date: lstat(path + name, &info) == 0 ? Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9 : 0)
        }
        let latest = dated.sorted { $0.date == $1.date ? $0.name < $1.name : $0.date > $1.date }.lazy
        return Array(latest.compactMap { NoteFile(url.appending(path: $0.name, directoryHint: .notDirectory)) }.prefix(limit))
    }

    /// The name of a note, with the folders inside that lead to it.
    func path(of file: NoteFile) -> String {
        let path = file.url.deletingPathExtension().path, root = url.path + "/"
        return path.hasPrefix(root) ? String(path.dropFirst(root.count)) : file.name
    }

    /// The note with this name, also one in a folder inside.
    func file(named name: String) -> NoteFile? {
        ["md", "txt"].lazy.compactMap { NoteFile(url.appending(path: "\(name).\($0)", directoryHint: .notDirectory)) }.first
    }

    /// Never waits for the cloud, unless `waits` says so.
    static func read(_ url: URL, waits: Bool = false) -> Reading {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return errno == ENOENT ? .missing : .unreadable(String(cString: strerror(errno)) + ".") }
        guard let file = NoteFile(url) else { return .refused("It is a link to another place or no file at all, so jpy leaves it alone.") }
        guard file.stamp.size <= sizeLimit else { return .refused("It is too large for a note. Another app can open it.") }
        if file.isInCloud, !waits { return .inCloud(file) }
        // It may have become a link or a pipe since.
        let handle = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard handle >= 0 else { return .unreadable(String(cString: strerror(errno)) + ".") }
        do {
            let data = try FileHandle(fileDescriptor: handle, closeOnDealloc: true).read(upToCount: Int(sizeLimit)) ?? Data()
            let text = String(decoding: data, as: UTF8.self)
            // The same bytes come back when it is saved, or it is not opened at all.
            guard !data.contains(0), text.utf8.elementsEqual(data) else { return .refused("It is not plain text in UTF-8.") }
            return .text(text, NoteFile(url) ?? file)
        } catch { return .unreadable(error.localizedDescription) }
    }

    // MARK: Writing

    /// Writes over the file only while it still holds `saved`. When somebody else changed it, this text gets a file of its own and `isCopy` is true.
    func save(_ text: String, to file: NoteFile?, knowing saved: String, name: String, ending: String) throws -> (file: NoteFile, isCopy: Bool) {
        guard let file else { return (try create(text, name: name, ending: ending), false) }
        let place = file.url.deletingLastPathComponent()
        switch Self.read(file.url) {
        case .text(let disk, let now) where disk == text: return (now, false)
        case .text(let disk, _) where disk == saved || disk.isEmpty: return (try replace(file.url, with: text), false)
        // The cloud took the words away to save space, and nobody changed them.
        case .inCloud(let now) where now.stamp == file.stamp: return (try replace(file.url, with: text), false)
        case .missing:
            // Somebody gave it another name meanwhile. The words belong there, not in a second file under the old one.
            if let moved = Self.moved(file, in: place) { return try save(text, to: moved, knowing: saved, name: name, ending: ending) }
            return (try create(text, name: name, ending: ending, in: place), false)
        default: return (try create(text, name: name, ending: ending, in: place), true)
        }
    }

    private static func moved(_ file: NoteFile, in place: URL) -> NoteFile? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? []
        return names.lazy.filter(isNote).compactMap { NoteFile(place.appending(path: $0, directoryHint: .notDirectory)) }.first { $0.number == file.number }
    }

    /// Never touches a file that is there: the next free name is taken.
    func create(_ text: String, name: String, ending: String, in old: URL? = nil) throws -> NoteFile {
        var parts = name.split(separator: "/").map(String.init)
        let last = parts.popLast() ?? "Note", place = try old.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? inside(parts)
        let draft = try draft(text, for: place)
        defer { try? FileManager.default.removeItem(at: draft.deletingLastPathComponent()) }
        return try move(draft, to: last, in: place, ending: ending)
    }

    /// Gives a file another name, or the next free one like it.
    func rename(_ file: NoteFile, to name: String) throws -> NoteFile {
        let base = file.name.lowercased(), wanted = name.lowercased()
        // "Plan 2" is what "Plan" became when there was one already.
        if base == wanted || base.hasPrefix(wanted + " ") && Int(base.dropFirst(wanted.count + 1)) != nil { return file }
        guard NoteFile(file.url)?.stamp == file.stamp else { return file }
        return try move(file.url, to: name, in: file.url.deletingLastPathComponent(), ending: file.url.pathExtension)
    }

    private func move(_ source: URL, to name: String, in place: URL, ending: String) throws -> NoteFile {
        for number in 1...999 {
            let target = place.appending(path: "\(name)\(number == 1 ? "" : " \(number)").\(ending)", directoryHint: .notDirectory)
            do { try FileManager.default.moveItem(at: source, to: target) } catch CocoaError.fileWriteFileExists { continue }
            guard let file = NoteFile(target) else { break }
            return file
        }
        throw Failure("There are too many notes named \(name).")
    }

    /// Keeps the date it was made, its tags and who may read it.
    private func replace(_ url: URL, with text: String) throws -> NoteFile {
        let draft = try draft(text, for: url)
        defer { try? FileManager.default.removeItem(at: draft.deletingLastPathComponent()) }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: draft)
        guard let file = NoteFile(url) else { throw CocoaError(.fileWriteUnknown) }
        return file
    }

    /// Whole before it takes its place, so a full disk costs nothing.
    private func draft(_ text: String, for target: URL) throws -> URL {
        let draft = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true).appending(path: "note")
        do { try Data(text.utf8).write(to: draft) } catch {
            try? FileManager.default.removeItem(at: draft.deletingLastPathComponent())
            throw error
        }
        return draft
    }

    /// Makes folders inside this one, for notes of the day. Never this one: a drive that is not connected must not become a folder.
    private func inside(_ parts: [String]) throws -> URL {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { throw Failure("\(name) is not there.") }
        return try parts.reduce(url) { place, part in
            let next = place.appending(path: part, directoryHint: .isDirectory)
            let kind = try? FileManager.default.attributesOfItem(atPath: next.path)[.type] as? FileAttributeType
            if kind == nil { try FileManager.default.createDirectory(at: next, withIntermediateDirectories: false) }
            guard kind == nil || kind == .typeDirectory else { throw Failure("\(part) in \(name) leads to another place.") }
            return next
        }
    }

    /// Takes away a file jpy made for a note that stayed blank.
    func removeBlank(_ file: NoteFile) throws {
        guard NoteFile(file.url)?.stamp.size == 0 else { return }
        try FileManager.default.removeItem(at: file.url)
    }
}
