import Foundation
import UniformTypeIdentifiers

/// What a person made in jpy, in one file. Copies, the shelf and tokens stay out: they are private, large or tied to one Mac.
struct AppBackup: Codable, Equatable {
    enum Failure: Error, Equatable {
        case notABackup, tooLarge, tooNew
        case unreadable(String)
        case unsaved

        var message: String {
            switch self {
            case .notABackup: "This is not a jpy backup."
            case .tooLarge: "This is too large for a jpy backup, which takes 64 MB."
            case .tooNew: "A newer jpy made this backup. Update jpy on this Mac first."
            case .unreadable(let name): "jpy could not read \(name), so it stopped. Nothing changed."
            case .unsaved: "jpy could not save your latest notes or scripts. Check that this Mac has free space."
            }
        }
    }

    static let type = UTType(filenameExtension: "jpybackup", conformingTo: .json) ?? .json
    static let sizeLimit = 64 * 1024 * 1024
    private static let format = "jpy-backup"
    private static let version = 1
    static let settingKeys = [Preferences.key, TimerModel.focusKey, ColorPicker.key]
    private static let topFiles = ["note.txt", "scripts.json", "script.txt", "countdowns.json", "links.json", "snippets.json", "search-options.json"]

    private let format: String
    private let version: Int
    let app: AppVersion?
    let made: Date
    /// By their place in jpy's folder.
    let files: [String: Data]
    let settings: [String: Data]

    var noteCount: Int { files.keys.filter { $0 == "note.txt" || Self.isExtraNote($0) }.count }

    // MARK: Making

    /// Fails when a file is there but cannot be read, because a backup with a hole looks complete.
    init(folder: URL, defaults: UserDefaults, app: AppVersion? = .current, now: Date = .now) throws(Failure) {
        (format, version, self.app, made) = (Self.format, Self.version, app, now)
        var files: [String: Data] = [:]
        for name in try Self.names(in: folder) {
            guard let data = try? Data(contentsOf: folder.appending(path: name)) else { throw .unreadable(name) }
            files[name] = data
        }
        self.files = files
        settings = Self.settingKeys.reduce(into: [:]) { $0[$1] = defaults.data(forKey: $1) }
    }

    /// Fails when it would be larger than what can be opened again.
    var data: Data {
        get throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(self)
            guard data.count <= Self.sizeLimit else { throw Failure.tooLarge }
            return data
        }
    }

    // MARK: Opening

    init(_ data: Data, current: AppVersion? = .current) throws(Failure) {
        struct Label: Decodable { var format: String; var version: Int }
        guard data.count <= Self.sizeLimit else { throw .tooLarge }
        guard let label = try? JSONDecoder().decode(Label.self, from: data), label.format == Self.format else { throw .notABackup }
        guard label.version <= Self.version else { throw .tooNew }
        guard let backup = try? JSONDecoder().decode(Self.self, from: data),
              // A name from outside must not lead out of jpy's folder.
              backup.files.keys.allSatisfy(Self.isOurs), backup.settings.keys.allSatisfy(Self.settingKeys.contains) else { throw .notABackup }
        guard backup.settings.values.allSatisfy({ (data: Data) -> Bool in
            (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)).map(Preferences.isReasonable) ?? true
        }) else { throw .notABackup }
        if let app = backup.app, let current, app > current { throw .tooNew }
        self = backup
    }

    init(contentsOf url: URL) throws(Failure) {
        let hasScope = url.startAccessingSecurityScopedResource()
        defer { if hasScope { url.stopAccessingSecurityScopedResource() } }
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true, let file = try? FileHandle(forReadingFrom: url) else { throw .notABackup }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: Self.sizeLimit + 1) else { throw .notABackup }
        try self.init(data)
    }

    // MARK: Restoring

    /// Replaces what is there and returns the backup of it that was kept first. When something fails, all of it goes back.
    @discardableResult
    func restore(to folder: URL, defaults: UserDefaults, now: Date = .now) throws -> URL {
        let old = try AppBackup(folder: folder, defaults: defaults, now: now)
        let day = now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: .current))
        let kept = folder.appending(path: "Before restoring \(day).jpybackup", directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try old.data.write(to: kept, options: .atomic)
        try replaceFiles(in: folder)
        for key in Self.settingKeys { defaults.set(settings[key], forKey: key) }
        return kept
    }

    /// Writes all of it beside the old files before it touches one of them. After that files only change places, which works on a full disk too, also back again.
    private func replaceFiles(in folder: URL) throws {
        let stage = folder.appending(path: ".restoring-\(UUID().uuidString)"), new = stage.appending(path: "new"), before = stage.appending(path: "before")
        defer { try? FileManager.default.removeItem(at: stage) }
        for (name, data) in files {
            try Self.makeRoom(for: new.appending(path: name))
            try data.write(to: new.appending(path: name))
        }
        var moved: [(from: URL, to: URL)] = []
        func move(_ name: String, from: URL, to: URL) throws {
            let (from, to) = (from.appending(path: name), to.appending(path: name))
            try Self.makeRoom(for: to)
            try FileManager.default.moveItem(at: from, to: to)
            moved.append((from, to))
        }
        do {
            for name in try Self.names(in: folder) { try move(name, from: folder, to: before) }
            for name in files.keys { try move(name, from: new, to: folder) }
        } catch {
            for (from, to) in moved.reversed() { try? FileManager.default.moveItem(at: to, to: from) }
            throw error
        }
    }

    private static func makeRoom(for file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    // MARK: Names

    private static func names(in folder: URL) throws(Failure) -> [String] {
        let path = folder.appending(path: "notes").path
        var isFolder: ObjCBool = false, notes: [String] = []
        if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue {
            do { notes = try FileManager.default.contentsOfDirectory(atPath: path) } catch { throw .unreadable("notes") }
        }
        return (topFiles + notes.map { "notes/\($0)" }).filter { isOurs($0) && FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    private static func isOurs(_ name: String) -> Bool { topFiles.contains(name) || name == "notes/last.json" || isExtraNote(name) }
    private static func isExtraNote(_ name: String) -> Bool { name.wholeMatch(of: #/notes/note-\d+\.txt/#) != nil }
}
