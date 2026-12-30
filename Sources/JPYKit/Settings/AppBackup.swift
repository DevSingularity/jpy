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
            case .tooLarge: "This file is too large to be a jpy backup."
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
        for name in Self.names(in: folder) {
            guard let data = try? Data(contentsOf: folder.appending(path: name)) else { throw .unreadable(name) }
            files[name] = data
        }
        self.files = files
        settings = Self.settingKeys.reduce(into: [:]) { $0[$1] = defaults.data(forKey: $1) }
    }

    var data: Data {
        get throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return try encoder.encode(self)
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
        do {
            try write(to: folder)
        } catch {
            try? old.write(to: folder)
            throw error
        }
        for key in Self.settingKeys { defaults.set(settings[key], forKey: key) }
        return kept
    }

    private func write(to folder: URL) throws {
        for (name, data) in files {
            let url = folder.appending(path: name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        for name in Self.names(in: folder) where files[name] == nil { try FileManager.default.removeItem(at: folder.appending(path: name)) }
    }

    // MARK: Names

    private static func names(in folder: URL) -> [String] {
        let notes = (try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "notes").path)) ?? []
        return (topFiles + notes.map { "notes/\($0)" }).filter { isOurs($0) && FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    private static func isOurs(_ name: String) -> Bool { topFiles.contains(name) || name == "notes/last.json" || isExtraNote(name) }
    private static func isExtraNote(_ name: String) -> Bool { name.wholeMatch(of: #/notes/note-\d+\.txt/#) != nil }
}
