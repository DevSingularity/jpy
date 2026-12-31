import Foundation

/// The history on disk: one SQLite file, with images beside it. Calls run in order on one queue.
final class ClipboardStore: @unchecked Sendable {
    /// Written by a later jpy in a way this one cannot read. Nothing is changed.
    struct TooNew: Error {}

    private static let version = 1
    static let standardFolder = URL.applicationSupportDirectory.appending(path: "jpy/clipboard")

    private let folder: URL
    private let queue = DispatchQueue(label: "jpy.clipboard.store", qos: .userInitiated)
    private var opened: SQLiteDatabase?
    /// Copies that are not written yet, to read them from.
    private var unsaved: [String: ClipboardEntry] = [:]
    /// Everything that is not written yet, in order. A full disk keeps it here until the next change.
    private var waiting: [(SQLiteDatabase) throws -> Void] = []
    private var isBehind = false
    /// Called on the store's queue with false when copies stop being written, and with true once all of them are.
    var onSaving: (@Sendable (Bool) -> Void)?

    init(folder: URL) { self.folder = folder }

    private var file: URL { folder.appending(path: "history.sqlite") }
    private var images: URL { folder.appending(path: "images") }
    func imageURL(_ name: String) -> URL { images.appending(path: name) }

    // MARK: Reading

    func load() async throws -> [ClipboardItem] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    let items = try self.startingOver { try self.readItems() }
                    try? self.removeLostImages(self.database())
                    return items
                })
            }
        }
    }

    func payload(for item: ClipboardItem) async -> ClipboardPayload {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.readPayload(item)) }
        }
    }

    /// For drags, which need their content before the pointer moves on.
    func payloadNow(for item: ClipboardItem) -> ClipboardPayload { queue.sync { readPayload(item) } }

    // MARK: Writing

    func save(_ entries: [ClipboardEntry]) {
        queue.async { for entry in entries { self.unsaved[entry.item.id] = entry } }
        write { database in
            try database.transaction { for entry in entries { try self.insert(entry, into: database) } }
            for entry in entries { self.unsaved[entry.item.id] = nil }
        }
    }

    /// Waits for everything that is still being written.
    func finish() { queue.sync { if isBehind { catchUp() } } }

    func setPinned(_ isPinned: Bool, group: UUID?, id: String) {
        write { try $0.run("UPDATE items SET pinned = ?, groupID = ? WHERE id = ?", [.int(isPinned ? 1 : 0), .text(group?.uuidString), .text(id)]) }
    }

    func setReading(_ reading: ClipboardImageReader.Reading, id: String) {
        write { try $0.run("UPDATE items SET found = ?, code = ? WHERE id = ?", [.text(reading.text), .text(reading.code), .text(id)]) }
    }

    func setName(_ name: String?, id: String) {
        write { try $0.run("UPDATE items SET name = ? WHERE id = ?", [.text(name), .text(id)]) }
    }

    func setUsed(_ date: Date, id: String) {
        write { try $0.run("UPDATE items SET used = ? WHERE id = ?", [.real(date.timeIntervalSinceReferenceDate), .text(id)]) }
    }

    func forgetUses() { write { try $0.run("UPDATE items SET used = NULL WHERE used IS NOT NULL") } }

    func delete(_ items: [ClipboardItem]) {
        erase { database in
            try database.transaction {
                for item in items { try database.run("DELETE FROM items WHERE id = ?", [.text(item.id)]) }
            }
            for name in items.compactMap(\.image) { try? FileManager.default.removeItem(at: self.imageURL(name)) }
        }
    }

    /// Reads the copies for undo and deletes them. Both are in line at once, so quitting right after cannot bring them back.
    func take(_ items: [ClipboardItem], _ taken: @escaping @Sendable ([ClipboardEntry]) -> Void) {
        queue.async { taken(items.map { ClipboardEntry(item: $0, payload: self.readPayload($0)) }) }
        delete(items)
    }

    func clear(keepsPinned: Bool) {
        erase { database in
            try database.run("DELETE FROM items" + (keepsPinned ? " WHERE pinned = 0" : ""))
            for url in self.setAside + (keepsPinned ? [] : [self.keptPicturesFolder]) { try? FileManager.default.removeItem(at: url) }
            try self.removeLostImages(database)
            // Needs room for a second file. What was deleted is overwritten already.
            try? database.run("VACUUM")
        }
    }

    private func write(_ work: @escaping (SQLiteDatabase) throws -> Void) {
        queue.async {
            self.waiting.append(work)
            self.catchUp()
        }
    }

    /// Deleting makes room and can be about something private, so a full disk does not put it off.
    private func erase(_ work: @escaping (SQLiteDatabase) throws -> Void) {
        write(work)
        queue.async {
            guard self.isBehind, let database = try? self.database() else { return }
            // The one on disk needs room.
            try? database.run("PRAGMA journal_mode = MEMORY")
            defer { try? database.run("PRAGMA journal_mode = DELETE") }
            // All in order, because clearing keeps what was pinned just before. From the first failure on they stay in line and run again.
            let written = self.waiting.map { (try? $0(database)) != nil }.prefix { $0 }
            self.waiting.removeFirst(written.count)
            self.catchUp()
        }
    }

    // MARK: On the queue

    private func catchUp() {
        do {
            while let next = waiting.first {
                try repairing(next)
                waiting.removeFirst()
            }
            if isBehind { onSaving?(true) }
            isBehind = false
        } catch {
            isBehind = true
            onSaving?(false)
        }
    }

    private func database() throws -> SQLiteDatabase {
        if let opened { return opened }
        try keepPicturesWithoutHistory()
        try prepareFolder()
        let database = try startingOver { try open() }
        opened = database
        return database
    }

    /// Damage can show when the file is opened, or only once the damaged part is read.
    private func startingOver<T>(_ work: () throws -> T) throws -> T {
        do { return try work() } catch let error as SQLiteError where error.isUnreadable {
            opened = nil
            // Set aside rather than overwritten. Clearing the history removes it.
            try FileManager.default.moveItem(at: file, to: folder.appending(path: Self.asidePrefix + "\(UUID().uuidString).sqlite"))
            return try work()
        }
    }

    /// The list can be fine while an index is damaged, which only shows when something is written or looked up.
    private func repairing<T>(_ work: (SQLiteDatabase) throws -> T) throws -> T {
        do { return try work(database()) } catch let error as SQLiteError where error.isUnreadable {
            try moveToNewFile()
            return try work(database())
        }
    }

    /// Stays set aside only when its copies cannot be read either.
    private func moveToNewFile() throws {
        opened = nil
        let old = folder.appending(path: Self.asidePrefix + "\(UUID().uuidString).sqlite")
        try FileManager.default.moveItem(at: file, to: old)
        do {
            let database = try database()
            try database.run("ATTACH ? AS old", [.text(old.path)])
            defer { try? database.run("DETACH old") }
            // Without an order SQLite copies the damaged index as well.
            try database.run("INSERT INTO items (\(Self.columns)) SELECT \(Self.columns) FROM old.items ORDER BY rowid")
        } catch let error as SQLiteError where error.isUnreadable {
            return
        } catch {
            opened = nil
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: old, to: file)
            throw error
        }
        try FileManager.default.removeItem(at: old)
    }

    private static let columns = """
        id, kind, text, files, image, width, height, bytes, words, found, rich, richType, bundleID, sourceName, date, pinned, groupID, name, code, used
        """
    private static let asidePrefix = "unreadable-"
    private var setAside: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(Self.asidePrefix) }
    }

    /// Images a crash left without a copy. A history that was set aside may still name them.
    private func removeLostImages(_ database: SQLiteDatabase) throws {
        guard setAside.isEmpty else { return }
        let kept = Set(try database.query("SELECT image FROM items WHERE image IS NOT NULL") { $0.text(0) ?? "" })
        for url in (try? FileManager.default.contentsOfDirectory(at: images, includingPropertiesForKeys: nil)) ?? [] where !kept.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: Pictures without a history

    var keptPicturesFolder: URL { folder.appending(path: "kept-pictures") }
    /// There until somebody has read in Settings that pictures were kept.
    private var keptPicturesNews: URL { keptPicturesFolder.appending(path: ".new") }

    /// 0 once `noteKeptPictures` was called.
    var newKeptPictures: Int { FileManager.default.fileExists(atPath: keptPicturesNews.path) ? pictures(in: keptPicturesFolder).count : 0 }
    func noteKeptPictures() { try? FileManager.default.removeItem(at: keptPicturesNews) }

    private func pictures(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    }

    /// Someone deleted or lost only the history file. Without it nothing names the pictures, and the next look for lost ones would delete them all.
    private func keepPicturesWithoutHistory() throws {
        guard !FileManager.default.fileExists(atPath: file.path), setAside.isEmpty else { return }
        let left = pictures(in: images)
        guard !left.isEmpty else { return }
        try FileManager.default.createDirectory(at: keptPicturesFolder, withIntermediateDirectories: true, attributes: Self.owner)
        try Data().write(to: keptPicturesNews)
        for picture in left {
            let place = keptPicturesFolder.appending(path: picture.lastPathComponent)
            // One with the same name is from an earlier time.
            let isTaken = FileManager.default.fileExists(atPath: place.path)
            try FileManager.default.moveItem(at: picture, to: isTaken ? keptPicturesFolder.appending(path: "\(UUID().uuidString)-\(picture.lastPathComponent)") : place)
        }
    }

    private static let owner: [FileAttributeKey: Any] = [.posixPermissions: 0o700]

    private func prepareFolder() throws {
        let owner = Self.owner
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true, attributes: owner)
        for url in [folder, images] { try FileManager.default.setAttributes(owner, ofItemAtPath: url.path) }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(values)
    }

    private func open() throws -> SQLiteDatabase {
        let database = try SQLiteDatabase(path: file.path)
        // Raise it only for a change an older jpy cannot live with. New columns are none.
        let version = try database.query("PRAGMA user_version") { $0.int(0) }.first ?? 0
        guard version <= Self.version else { throw TooNew() }
        if version < Self.version { try database.run("PRAGMA user_version = \(Self.version)") }
        // Overwrites deleted copies instead of leaving them in free pages.
        try database.run("PRAGMA secure_delete = ON")
        try database.run("""
            CREATE TABLE IF NOT EXISTS items (
                id TEXT PRIMARY KEY, kind TEXT NOT NULL, text TEXT NOT NULL, files TEXT, image TEXT,
                width INTEGER, height INTEGER, bytes INTEGER, words INTEGER, found TEXT,
                rich BLOB, richType TEXT, bundleID TEXT, sourceName TEXT NOT NULL, date REAL NOT NULL, pinned INTEGER NOT NULL
            )
            """)
        // Added over time, so older histories lack some of them.
        let columns = Set(try database.query("PRAGMA table_info(items)", [], { $0.text(1) }))
        for (name, type) in [("groupID", "TEXT"), ("name", "TEXT"), ("code", "TEXT"), ("used", "REAL")] where !columns.contains(name) {
            try database.run("ALTER TABLE items ADD COLUMN \(name) \(type)")
        }
        try database.run("CREATE INDEX IF NOT EXISTS byDate ON items (date DESC)")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return database
    }

    private func readItems() throws -> [ClipboardItem] {
        let limit = ClipboardItem.excerptLength
        return try database().query("""
            SELECT id, kind, substr(text, 1, \(limit)), length(text) > \(limit), files, image, width, height, bytes, words, found,
                   richType IS NOT NULL, bundleID, sourceName, date, pinned, groupID, name, code, used
            FROM items ORDER BY MAX(date, COALESCE(used, date)) DESC
            """) { row -> ClipboardItem? in
            guard let id = row.text(0), let kind = row.text(1).flatMap(ClipboardItem.Kind.init) else { return nil }
            let files = row.blob(4).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
            var item = ClipboardItem(id: id, kind: kind, text: row.text(2) ?? "", files: files, found: row.text(10),
                                     source: ClipboardSource(bundleID: row.text(12), name: row.text(13) ?? ""),
                                     date: Date(timeIntervalSinceReferenceDate: row.real(14)))
            item.isTruncated = row.int(3) == 1
            item.image = row.text(5)
            (item.width, item.height, item.bytes, item.words) = (row.int(6), row.int(7), row.int(8), row.int(9))
            item.isRich = row.int(11) == 1
            item.isPinned = row.int(15) == 1
            item.group = row.text(16).flatMap(UUID.init)
            item.name = row.text(17)
            item.code = row.text(18)
            item.used = row.date(19)
            return item
        }.compactMap { $0 }
    }

    private func readPayload(_ item: ClipboardItem) -> ClipboardPayload {
        if let entry = unsaved[item.id] { return entry.payload }
        if let image = item.image { return ClipboardPayload(image: try? Data(contentsOf: imageURL(image))) }
        let stored = try? repairing {
            try $0.query("SELECT text, richType, rich FROM items WHERE id = ?", [.text(item.id)]) { row in
                ClipboardPayload(text: row.text(0) ?? "", rich: Self.unpack(row.blob(2) ?? Data(), type: row.text(1)))
            }
        }.first
        return stored ?? ClipboardPayload(text: item.text)
    }

    private func size(of url: URL) -> Int? { try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize }

    private func insert(_ entry: ClipboardEntry, into database: SQLiteDatabase) throws {
        let item = entry.item
        if let name = item.image, let data = entry.payload.image, size(of: imageURL(name)) != data.count {
            // Whole or not at all: a part of it would pass for the picture from then on.
            try data.write(to: imageURL(name), options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: imageURL(name).path)
        }
        let files = item.files.isEmpty ? nil : String(decoding: try JSONEncoder().encode(item.files), as: UTF8.self)
        let text = item.kind == .link ? item.text : entry.payload.text
        let rich = try Self.pack(entry.payload.rich)
        try database.run("""
            INSERT INTO items (\(Self.columns))
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (id) DO UPDATE SET rich = excluded.rich, richType = excluded.richType, bundleID = excluded.bundleID,
                sourceName = excluded.sourceName, date = excluded.date, used = excluded.used
            """, [.text(item.id), .text(item.kind.rawValue), .text(text), .text(files), .text(item.image),
                  .int(item.width), .int(item.height), .int(item.bytes), .int(item.words), .text(item.found),
                  .blob(rich?.data), .text(rich?.type), .text(item.source.bundleID), .text(item.source.name),
                  .real(item.date.timeIntervalSinceReferenceDate), .int(item.isPinned ? 1 : 0), .text(item.group?.uuidString),
                  .text(item.name), .text(item.code), .real(item.used?.timeIntervalSinceReferenceDate)])
    }

    // MARK: Styled versions

    /// Marks a cell that holds several versions. A single one is stored under its own type, as it always was.
    private static let several = "several"

    private static func pack(_ rich: [ClipboardPayload.Rich]) throws -> ClipboardPayload.Rich? {
        guard rich.count > 1 else { return rich.first }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return .init(type: several, data: try encoder.encode(rich))
    }

    private static func unpack(_ data: Data, type: String?) -> [ClipboardPayload.Rich] {
        guard let type else { return [] }
        guard type == several else { return [.init(type: type, data: data)] }
        return (try? PropertyListDecoder().decode([ClipboardPayload.Rich].self, from: data)) ?? []
    }
}
