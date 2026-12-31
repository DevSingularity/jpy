import Foundation

struct CapturePicture: Identifiable, Hashable, Sendable {
    let url: URL
    let date: Date
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// The last few pictures. The folder is the list, so nothing can disagree with it.
struct CaptureStore {
    let folder: URL

    static let standard = CaptureStore(folder: .applicationSupportDirectory.appending(path: "jpy/captures"))

    /// Newest first.
    func load() -> [CapturePicture] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        return files
            .filter { ["png", "jpg"].contains($0.pathExtension) }
            .map { CapturePicture(url: $0, date: (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
            // Names hold the time, which settles pictures taken within one tick of the file system.
            .sorted { ($0.date, $0.name) > ($1.date, $1.name) }
    }

    /// Pictures of a screen can show anything, so only this account can open them and Time Machine leaves them out.
    private func prepareFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var values = URLResourceValues(), folder = folder
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    /// Where the next picture is written before anybody decided to keep it. In a folder of its own, so it never is in the list.
    /// The name may not start with a dot: macOS's tool saves to a dotted name first, and then fails to move the file onto itself.
    /// Ones a crash left behind go first.
    func draft(_ format: CaptureOptions.Format) throws -> URL {
        try prepareFolder()
        let drafts = folder.appending(path: "drafts", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: drafts, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.contentsOfDirectory(at: drafts, includingPropertiesForKeys: nil).forEach(removeDraft)
        return drafts.appending(path: "\(UUID().uuidString).\(format.fileExtension)")
    }

    func removeDraft(_ file: URL) { try? FileManager.default.removeItem(at: file) }

    func add(_ data: Data, format: CaptureOptions.Format, at date: Date) throws {
        try prepareFolder()
        try Self.write(data, into: folder, format: format, at: date)
    }

    func prune(to limit: Int) { load().dropFirst(limit).forEach(remove) }

    func remove(_ picture: CapturePicture) { try? FileManager.default.removeItem(at: picture.url) }

    /// Never replaces a file that is there.
    @discardableResult
    static func write(_ data: Data, into folder: URL, format: CaptureOptions.Format, at date: Date) throws -> URL {
        let name = name(at: date)
        for number in 1... {
            let file = folder.appending(path: "\(name)\(number == 1 ? "" : " \(number)").\(format.fileExtension)")
            do {
                try data.write(to: file, options: .withoutOverwriting)
                return file
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteUnknown)
    }

    static func name(at date: Date, timeZone: TimeZone = .current) -> String {
        let style = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone, calendar: .init(identifier: .gregorian))
        return "Capture \(date.formatted(style))"
    }
}
